using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Gabiru.Api.Integrations.Marketplaces;

namespace Gabiru.Api.Integrations.Shopee;

// Único local autorizado a fazer chamadas externas da integração.
public sealed class ShopeeClient(HttpClient http, IConfiguration configuration)
{
    public async Task<MarketplaceResult> TestAsync(ShopeeSettings settings, ShopeeCredentials credentials, CancellationToken ct)
    {
        if (!configuration.GetValue<bool>("ExperimentalFeatures:ShopeeIntegration"))
            return new(false, "disabled", "Integração desativada.");
        if (!credentials.CanTest)
            return new(false, "credentials_missing", "Configure um token válido e sua data de expiração no servidor.");

        const string path = "/api/v2/shop/get_shop_info";
        var host = settings.Environment == "production"
            ? "https://partner.shopeemobile.com" : "https://partner.test-stable.shopeemobile.com";
        var timestamp = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        var sign = Sign(credentials.PartnerKey, $"{settings.PartnerId}{path}{timestamp}{credentials.AccessToken}{settings.ShopId}");
        var url = $"{host}{path}?partner_id={settings.PartnerId}&timestamp={timestamp}&shop_id={settings.ShopId}" +
            $"&access_token={Uri.EscapeDataString(credentials.AccessToken!)}&sign={sign}";
        try
        {
            using var timeout = CancellationTokenSource.CreateLinkedTokenSource(ct);
            timeout.CancelAfter(TimeSpan.FromSeconds(10));
            using var response = await http.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, timeout.Token);
            if (!response.IsSuccessStatusCode)
                return new(false, $"http_{(int)response.StatusCode}", "A Shopee recusou a consulta. Confira a autorização da loja.");
            // Limite inclusive para respostas chunked. Nunca registrar URL/token/corpo bruto.
            await response.Content.LoadIntoBufferAsync(256 * 1024, timeout.Token);
            using var document = JsonDocument.Parse(await response.Content.ReadAsStringAsync(timeout.Token));
            var root = document.RootElement;
            if (root.ValueKind != JsonValueKind.Object)
                return new(false, "invalid_response", "A Shopee retornou uma resposta inesperada.");
            if (root.TryGetProperty("error", out var error) && !string.IsNullOrEmpty(error.ToString()))
                return new(false, "provider_error", "A Shopee não autorizou a consulta. Confira o token e o ambiente.");
            // Sucesso somente com dados efetivos da loja, nunca apenas por HTTP 200.
            if (!root.TryGetProperty("shop_name", out _))
                return new(false, "invalid_response", "A resposta não contém os dados esperados da loja.");
            return new(true, "connected", "Conexão confirmada pela Shopee. Nenhum produto foi enviado.");
        }
        catch (OperationCanceledException) when (!ct.IsCancellationRequested)
        { return new(false, "timeout", "A Shopee demorou para responder. Tente novamente mais tarde."); }
        catch (HttpRequestException)
        { return new(false, "network_error", "Não foi possível acessar a Shopee. Tente novamente mais tarde."); }
        catch (JsonException)
        { return new(false, "invalid_response", "A Shopee retornou uma resposta inesperada."); }
    }

    public static string Sign(string key, string value) =>
        Convert.ToHexString(HMACSHA256.HashData(Encoding.UTF8.GetBytes(key), Encoding.UTF8.GetBytes(value))).ToLowerInvariant();
}
