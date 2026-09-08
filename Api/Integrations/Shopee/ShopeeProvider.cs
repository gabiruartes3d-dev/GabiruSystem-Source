using Gabiru.Api.Integrations.Marketplaces;

namespace Gabiru.Api.Integrations.Shopee;

public sealed class ShopeeProvider(ShopeeRepository repository, ShopeeAuthService auth, ShopeeClient client) : IMarketplaceProvider
{
    public string Name => "shopee";
    public Task<MarketplaceResult> ConnectAsync(string companyId, CancellationToken ct) => Task.FromResult(new MarketplaceResult(
        false, "not_implemented", "A autorização automática da loja será disponibilizada em uma próxima etapa. Nesta versão, os tokens são configurados com segurança no servidor."));

    public async Task<MarketplaceResult> TestConnectionAsync(string companyId, CancellationToken ct)
    {
        var settings = await repository.SettingsAsync(companyId, ct);
        if (settings is null) return new(false, "not_configured", "Configure a integração primeiro.");
        var credentials = auth.Credentials(settings);
        var result = credentials is null
            ? new MarketplaceResult(false, "credentials_missing", "As credenciais da loja precisam ser configuradas no servidor.")
            : await client.TestAsync(settings, credentials, ct);
        await repository.UpdateTestAsync(settings, result.Success, result.Success ? null : result.Code, ct);
        await repository.LogAsync(companyId, "test_connection", result.Success ? "success" : "error", result.Message, ct, code: result.Success ? null : result.Code);
        return result;
    }

    private static Task<MarketplaceResult> FutureOperation() => Task.FromResult(new MarketplaceResult(false,
        "not_implemented", "Operação ainda indisponível nesta versão experimental. Nenhum dado foi enviado à Shopee."));
    public Task<MarketplaceResult> PublishProductAsync(string companyId, string productId, CancellationToken ct) => FutureOperation();
    public Task<MarketplaceResult> UpdateProductAsync(string companyId, string productId, CancellationToken ct) => FutureOperation();
    public Task<MarketplaceResult> UpdateStockAsync(string companyId, string productId, CancellationToken ct) => FutureOperation();
    public Task<MarketplaceResult> GetOrdersAsync(string companyId, CancellationToken ct) => FutureOperation();
}
