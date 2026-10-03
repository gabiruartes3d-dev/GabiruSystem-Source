using System.Globalization;
using System.Net.Http.Json;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace Gabiru.Api.Integrations.Energy;

public sealed class AneelTariffService(HttpClient http, AneelTariffRepository repository)
{
    public const string DatasetUrl = "https://dadosabertos.aneel.gov.br/pt_BR/dataset/tarifas-distribuidoras-energia-eletrica";
    public const string ResourceId = "fcf2906c-7c32-4b9b-a637-054e7a5234f4";
    private const string DataStoreEndpoint = "https://dadosabertos.aneel.gov.br/api/3/action/datastore_search";
    private const int PageSize = 5000;

    public async Task<IReadOnlyList<AneelDistributor>> DistributorsAsync(CancellationToken ct)
    {
        using var json = await SearchAsync(new { resource_id = ResourceId, limit = 32000, fields = new[] { "NumCNPJDistribuidora", "SigAgente" }, distinct = true }, ct);
        return json.RootElement.GetProperty("result").GetProperty("records").EnumerateArray()
            .Select(x => new AneelDistributor(Digits(String(x, "NumCNPJDistribuidora")), String(x, "SigAgente")))
            .Where(x => x.Cnpj.Length > 0 && x.Name.Length > 0).DistinctBy(x => x.Cnpj).OrderBy(x => x.Name).ToArray();
    }

    public async Task<AneelTariffImportResult> ImportAsync(string cnpj, string actorId, CancellationToken ct)
    {
        cnpj = Digits(cnpj);
        if (cnpj.Length != 14) throw new ArgumentException("Informe o CNPJ de 14 dígitos da distribuidora.");
        var lastImport = await repository.LatestSuccessfulImportAsync(cnpj, ct);
        if (lastImport?.FinishedAt >= DateTime.UtcNow.AddHours(-24))
        {
            await repository.LogAsync(new AneelTariffImportLog
            {
                ActorId = actorId, DistributorCnpj = cnpj, Status = "skipped_recent", FinishedAt = DateTime.UtcNow
            }, ct);
            return new AneelTariffImportResult(0, true);
        }
        var log = new AneelTariffImportLog { ActorId = actorId, DistributorCnpj = cnpj };
        await repository.LogAsync(log, ct);
        try
        {
            var rows = new List<AneelTariff>();
            for (var offset = 0; ; offset += PageSize)
            {
                using var json = await SearchAsync(new { resource_id = ResourceId, limit = PageSize, offset, filters = new Dictionary<string, string> { ["NumCNPJDistribuidora"] = cnpj } }, ct);
                var result = json.RootElement.GetProperty("result");
                var records = result.GetProperty("records");
                foreach (var row in records.EnumerateArray())
                    if (TryMap(row, out var tariff)) rows.Add(tariff!);
                var total = result.GetProperty("total").GetInt32();
                if (records.GetArrayLength() == 0 || offset + records.GetArrayLength() >= total) break;
            }
            var unique = rows.DistinctBy(x => x.Id).ToArray();
            log.Imported = await repository.UpsertAsync(unique, ct);
            log.Status = "success";
            return new AneelTariffImportResult(log.Imported, false);
        }
        catch (Exception e)
        {
            log.Status = "error";
            log.Error = e.Message.Length > 1000 ? e.Message[..1000] : e.Message;
            throw;
        }
        finally
        {
            log.FinishedAt = DateTime.UtcNow;
            await repository.SaveLogAsync(log, CancellationToken.None);
        }
    }

    private async Task<JsonDocument> SearchAsync(object body, CancellationToken ct)
    {
        using var response = await http.PostAsJsonAsync(DataStoreEndpoint, body, ct);
        response.EnsureSuccessStatusCode();
        var json = await response.Content.ReadFromJsonAsync<JsonDocument>(cancellationToken: ct)
            ?? throw new InvalidDataException("A ANEEL retornou uma resposta vazia.");
        if (!json.RootElement.TryGetProperty("success", out var success) || !success.GetBoolean())
        {
            json.Dispose();
            throw new InvalidDataException("A consulta ao DataStore da ANEEL falhou.");
        }
        return json;
    }

    public static bool TryMap(JsonElement row, out AneelTariff? tariff)
    {
        tariff = null;
        var unit = String(row, "DscUnidadeTerciaria");
        var baseTariff = String(row, "DscBaseTarifaria");
        if (!baseTariff.Equals("Tarifa de Aplicação", StringComparison.OrdinalIgnoreCase)) return false;
        var scale = unit.Equals("MWh", StringComparison.OrdinalIgnoreCase) ? 1000m : unit.Equals("kWh", StringComparison.OrdinalIgnoreCase) ? 1m : 0m;
        if (scale == 0 || !Decimal(row, "VlrTUSD", out var tusd) || !Decimal(row, "VlrTE", out var te)) return false;
        if (!Date(row, "DatInicioVigencia", out var from)) return false;
        DateTime? until = Date(row, "DatFimVigencia", out var end) ? end : null;
        var cnpj = Digits(String(row, "NumCNPJDistribuidora"));
        var group = String(row, "DscSubGrupo");
        var @class = String(row, "DscClasse");
        var subclass = String(row, "DscSubClasse");
        var modality = String(row, "DscModalidadeTarifaria");
        var time = String(row, "NomPostoTarifario");
        var detail = String(row, "DscDetalhe");
        var identity = string.Join('|', cnpj, group, @class, subclass, modality, time, detail, from.ToString("yyyy-MM-dd"), until?.ToString("yyyy-MM-dd"), unit, tusd, te);
        var id = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(identity)));
        tariff = new AneelTariff
        {
            Id = id, DistributorCnpj = cnpj, Distributor = String(row, "SigAgente"), TariffGroup = group,
            Class = @class, Subclass = subclass, Modality = modality, BaseTariff = baseTariff, Detail = detail,
            TimeSlot = time, TusdPerKwh = tusd / scale, TePerKwh = te / scale, TotalPerKwh = (tusd + te) / scale,
            Unit = "R$/kWh", ValidFrom = from, ValidUntil = until, Resolution = String(row, "DscREH"), Source = "ANEEL Dados Abertos",
            SourceUrl = DatasetUrl, SourceGeneratedAt = Date(row, "DatGeracaoConjuntoDados", out var generated) ? generated : null
        };
        return cnpj.Length == 14;
    }

    private static string String(JsonElement row, string key) => row.TryGetProperty(key, out var value) ? value.ToString().Trim() : "";
    private static string Digits(string value) => new(value.Where(char.IsDigit).ToArray());
    private static bool Decimal(JsonElement row, string key, out decimal value)
    {
        var raw = String(row, key);
        // CKAN commonly serializes numeric JSON as 0.87773; parsing that first
        // with pt-BR would mistake the period for a thousands separator.
        if (raw.Contains(','))
            return decimal.TryParse(raw, NumberStyles.Any, CultureInfo.GetCultureInfo("pt-BR"), out value);
        return decimal.TryParse(raw, NumberStyles.Any, CultureInfo.InvariantCulture, out value);
    }
    private static bool Date(JsonElement row, string key, out DateTime value)
    {
        var raw = String(row, key);
        if (DateTime.TryParseExact(raw, ["dd/MM/yyyy", "d/M/yyyy", "yyyy-MM-dd"], CultureInfo.InvariantCulture, DateTimeStyles.None, out value))
        {
            value = DateTime.SpecifyKind(value.Date, DateTimeKind.Utc);
            return true;
        }
        if (DateTime.TryParse(raw, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out value)) return true;
        return DateTime.TryParse(raw, CultureInfo.GetCultureInfo("pt-BR"), DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out value);
    }
}
