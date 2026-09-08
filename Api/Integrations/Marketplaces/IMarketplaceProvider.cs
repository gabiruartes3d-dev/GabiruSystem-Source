namespace Gabiru.Api.Integrations.Marketplaces;

// Nenhuma referência a entidades mutáveis do catálogo principal.
public interface IMarketplaceProvider
{
    string Name { get; }
    Task<MarketplaceResult> ConnectAsync(string companyId, CancellationToken ct);
    Task<MarketplaceResult> TestConnectionAsync(string companyId, CancellationToken ct);
    Task<MarketplaceResult> PublishProductAsync(string companyId, string productId, CancellationToken ct);
    Task<MarketplaceResult> UpdateProductAsync(string companyId, string productId, CancellationToken ct);
    Task<MarketplaceResult> UpdateStockAsync(string companyId, string productId, CancellationToken ct);
    Task<MarketplaceResult> GetOrdersAsync(string companyId, CancellationToken ct);
}

public sealed record MarketplaceResult(bool Success, string Code, string Message);
