using System.Text.Json;
using System.Text.Json.Nodes;
using Gabiru.Api.Integrations.Energy;

static void Check(bool condition, string message)
{
    if (!condition) throw new Exception(message);
    Console.WriteLine($"OK: {message}");
}

static JsonElement Row(string unit, string baseTariff = "Tarifa de Aplicação") => JsonDocument.Parse(JsonSerializer.Serialize(new
{
    NumCNPJDistribuidora = "15.139.629/0001-94", SigAgente = "NEOENERGIA COELBA", DscSubGrupo = "B1",
    DscClasse = "RESIDENCIAL", DscSubClasse = "RESIDENCIAL", DscModalidadeTarifaria = "CONVENCIONAL",
    DscBaseTarifaria = baseTariff, DscUnidadeTerciaria = unit, DscDetalhe = "Consumo Ativo",
    NomPostoTarifario = "", DscREH = "3578", DatInicioVigencia = "22/04/2026", DatFimVigencia = "21/04/2027",
    VlrTUSD = "620.08000", VlrTE = "257.65000"
})).RootElement.Clone();

Check(AneelTariffService.TryMap(Row("MWh"), out var tariff), "Registro de aplicação B1 é reconhecido");
Check(tariff!.DistributorCnpj == "15139629000194", "CNPJ é armazenado normalizado");
Check(tariff.TusdPerKwh == 0.62008m && tariff.TePerKwh == 0.25765m, "TE e TUSD R$/MWh são convertidas para R$/kWh sem arredondar");
Check(tariff.TotalPerKwh == 0.87773m && tariff.Unit == "R$/kWh", "Total Coelba de referência é exato e usa unidade R$/kWh");
Check(tariff.ValidFrom == new DateTime(2026, 4, 22, 0, 0, 0, DateTimeKind.Utc) && tariff.ValidUntil == new DateTime(2027, 4, 21, 0, 0, 0, DateTimeKind.Utc), "Vigência é preservada como data UTC sem deslocamento de fuso");
Check(!AneelTariffService.TryMap(Row("kW"), out _), "Registro de demanda em kW é ignorado");
Check(!AneelTariffService.TryMap(Row("MWh", "Tarifa de Referência"), out _), "Base tarifária que não é de aplicação é ignorada");

// Troca unidade e registra novamente para garantir que registros em R$/kWh não são convertidos.
var kwhJson = JsonNode.Parse(Row("MWh").GetRawText())!.AsObject();
kwhJson["DscUnidadeTerciaria"] = "kWh";
Check(AneelTariffService.TryMap(JsonDocument.Parse(kwhJson.ToJsonString()).RootElement, out var direct) && direct!.TotalPerKwh == 877.73m,
    "Valores com unidade kWh permanecem em R$/kWh");
