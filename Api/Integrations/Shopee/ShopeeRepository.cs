using Gabiru.Api.Data;
using MongoDB.Driver;
using System.Security.Cryptography;
using System.Text;

namespace Gabiru.Api.Integrations.Shopee;

public sealed class ShopeeRepository(MongoDbContext db)
{
    private readonly IMongoCollection<ShopeeSettings> settings = db.ModuleCollection<ShopeeSettings>("experimental_shopee_settings");
    private readonly IMongoCollection<MarketplaceProductLink> links = db.ModuleCollection<MarketplaceProductLink>("experimental_shopee_product_links");
    private readonly IMongoCollection<ShopeeIntegrationLog> logs = db.ModuleCollection<ShopeeIntegrationLog>("experimental_shopee_logs");

    public Task<ShopeeSettings?> SettingsAsync(string company, CancellationToken ct) =>
        settings.Find(x => x.CompanyId == company).FirstOrDefaultAsync(ct)!;

    public Task SaveSettingsAsync(ShopeeSettings value, CancellationToken ct) => settings.ReplaceOneAsync(
        x => x.CompanyId == value.CompanyId, value, new ReplaceOptions { IsUpsert = true }, ct);

    public Task UpdateTestAsync(ShopeeSettings tested, bool success, string? code, CancellationToken ct) =>
        settings.UpdateOneAsync(x => x.CompanyId == tested.CompanyId && x.UpdatedAt == tested.UpdatedAt,
            Builders<ShopeeSettings>.Update.Set(x => x.LastTestAt, DateTime.UtcNow)
                .Set(x => x.LastTestSucceeded, success).Set(x => x.LastErrorCode, code), cancellationToken: ct);

    public Task<MarketplaceProductLink?> LinkAsync(string company, string product, CancellationToken ct) =>
        links.Find(x => x.CompanyId == company && x.ProductId == product).FirstOrDefaultAsync(ct)!;

    public Task<List<MarketplaceProductLink>> LinksAsync(string company, IEnumerable<string> products, CancellationToken ct) =>
        links.Find(Builders<MarketplaceProductLink>.Filter.Eq(x => x.CompanyId, company) &
            Builders<MarketplaceProductLink>.Filter.In(x => x.ProductId, products)).ToListAsync(ct);

    public Task SaveDraftAsync(string company, string product, string draft, CancellationToken ct)
    {
        // _id determinístico impede duplicação sem migração nem índice na coleção principal.
        var id = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes($"{company}:{product}")));
        var update = Builders<MarketplaceProductLink>.Update
            .SetOnInsert(x => x.CompanyId, company).SetOnInsert(x => x.ProductId, product)
            .SetOnInsert(x => x.Marketplace, "shopee").SetOnInsert(x => x.Status, "pending")
            .SetOnInsert(x => x.CreatedAt, DateTime.UtcNow)
            .Set(x => x.DraftJson, draft).Set(x => x.UpdatedAt, DateTime.UtcNow);
        return links.UpdateOneAsync(x => x.Id == id && x.CompanyId == company,
            update, new UpdateOptions { IsUpsert = true }, ct);
    }

    public Task DeleteDraftAsync(string company, string product, CancellationToken ct) =>
        links.DeleteOneAsync(x => x.CompanyId == company && x.ProductId == product && x.ExternalProductId == null, ct);

    public Task LogAsync(string company, string action, string result, string summary, CancellationToken ct,
        string? product = null, string? code = null) => logs.InsertOneAsync(new ShopeeIntegrationLog
        { CompanyId = company, Action = action, ProductId = product, Result = result, ErrorCode = code, Summary = summary }, cancellationToken: ct);

    public Task<List<ShopeeIntegrationLog>> LogsAsync(string company, int skip, CancellationToken ct) =>
        logs.Find(x => x.CompanyId == company).SortByDescending(x => x.CreatedAt).ThenByDescending(x => x.Id)
            .Skip(Math.Max(0, skip)).Limit(50).ToListAsync(ct);
}
