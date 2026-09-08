using MongoDB.Bson.Serialization.Attributes;
using System.Text.Json;

namespace Gabiru.Api.Integrations.Shopee;

public sealed class ShopeeSettings
{
    [BsonId] public string CompanyId { get; set; } = "";
    public long PartnerId { get; set; }
    public long ShopId { get; set; }
    public string Environment { get; set; } = "sandbox";
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;
    public DateTime? LastTestAt { get; set; }
    public bool LastTestSucceeded { get; set; }
    public string? LastErrorCode { get; set; }
    public DateTime? LastSyncAt { get; set; }
}

public sealed record ShopeeSettingsInput(long PartnerId, long ShopId, string Environment);

public sealed class MarketplaceProductLink
{
    [BsonId] public string Id { get; set; } = "";
    public string CompanyId { get; set; } = "";
    public string ProductId { get; set; } = "";
    public string Marketplace { get; set; } = "shopee";
    public string? ExternalProductId { get; set; }
    public string? ExternalSku { get; set; }
    public string Status { get; set; } = "pending";
    public string DraftJson { get; set; } = "{}";
    public DateTime? LastSyncAt { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;
}

public sealed record ShopeeProductDraft(
    string Title, string Description, decimal Price, int Stock,
    decimal WeightKg, decimal LengthCm, decimal WidthCm, decimal HeightCm,
    string CategoryId, string Brand, string Logistics,
    string[] Images, JsonElement Attributes, JsonElement Variations);

public sealed class ShopeeIntegrationLog
{
    [BsonId] public string Id { get; set; } = Guid.NewGuid().ToString("N");
    public string CompanyId { get; set; } = "";
    public string Action { get; set; } = "";
    public string? ProductId { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public string Result { get; set; } = "";
    public string? ErrorCode { get; set; }
    public string Summary { get; set; } = "";
}
