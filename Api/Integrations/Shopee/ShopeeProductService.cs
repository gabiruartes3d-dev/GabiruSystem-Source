using System.Text.Json;
using System.Text.Json.Nodes;
using Gabiru.Api.Models;
using Gabiru.Api.Services;

namespace Gabiru.Api.Integrations.Shopee;

public sealed class ShopeeProductService(EntityService products, ShopeeRepository repository)
{
    public async Task<object> ListAsync(AppUser user, int skip, CancellationToken ct)
    {
        var page = await products.ListAsync("Product", user, null, "name", 51, Math.Max(0, skip), ct);
        var visible = page.Take(50).ToList();
        var links = await repository.LinksAsync(user.CompanyId!, visible.Select(x => x["id"]!.ToString()), ct);
        return new
        {
            items = visible.Select(product => new
            {
                product = Summary(product),
                status = links.FirstOrDefault(x => x.ProductId == product["id"]!.ToString())?.Status ?? "not_published"
            }),
            hasMore = page.Count > 50
        };
    }

    public async Task<object?> DetailAsync(AppUser user, string productId, CancellationToken ct)
    {
        var product = await products.GetAsync("Product", productId, user, ct);
        if (product is null) return null;
        var link = await repository.LinkAsync(user.CompanyId!, productId, ct);
        return new
        {
            product = Summary(product),
            status = link?.Status ?? "not_published",
            externalProductId = link?.ExternalProductId,
            externalSku = link?.ExternalSku,
            lastSyncAt = link?.LastSyncAt,
            updatedAt = link?.UpdatedAt,
            draft = link is null ? null : JsonSerializer.Deserialize<ShopeeProductDraft>(link.DraftJson, JsonSerializerOptions.Web)
        };
    }

    public async Task<bool> SaveAsync(AppUser user, string productId, ShopeeProductDraft draft, CancellationToken ct)
    {
        if (await products.GetAsync("Product", productId, user, ct) is null) return false;
        Validate(draft);
        await repository.SaveDraftAsync(user.CompanyId!, productId, JsonSerializer.Serialize(draft, JsonSerializerOptions.Web), ct);
        await repository.LogAsync(user.CompanyId!, "save_draft", "success",
            "Rascunho salvo somente na integração; produto interno preservado.", ct, productId);
        return true;
    }

    public static void Validate(ShopeeProductDraft draft)
    {
        if (string.IsNullOrWhiteSpace(draft.Title) || draft.Title.Length > 256 ||
            draft.Description is null || draft.Description.Length > 10000 ||
            draft.CategoryId is null || draft.CategoryId.Length > 100 ||
            draft.Brand is null || draft.Brand.Length > 200 ||
            draft.Logistics is null || draft.Logistics.Length > 1000)
            throw new InvalidOperationException("Confira o título e o tamanho dos textos do rascunho.");
        if (draft.Price < 0 || draft.Price > 999999999 || draft.Stock < 0 || draft.Stock > 100000000 ||
            draft.WeightKg < 0 || draft.WeightKg > 100000 || draft.LengthCm < 0 || draft.LengthCm > 100000 ||
            draft.WidthCm < 0 || draft.WidthCm > 100000 || draft.HeightCm < 0 || draft.HeightCm > 100000)
            throw new InvalidOperationException("Informe preços, estoque, peso e dimensões válidos, sem valores negativos.");
        if (draft.Images is null || draft.Images.Length > 9 || draft.Images.Any(url =>
            url is null || url.Length > 2048 || !Uri.TryCreate(url, UriKind.Absolute, out var uri) ||
            uri.Scheme != Uri.UriSchemeHttps || !string.IsNullOrEmpty(uri.UserInfo)))
            throw new InvalidOperationException("Use até nove endereços HTTPS de imagens, sem credenciais na URL.");
        if (draft.Attributes.ValueKind != JsonValueKind.Object || draft.Variations.ValueKind != JsonValueKind.Array ||
            draft.Attributes.GetRawText().Length > 16000 || draft.Variations.GetRawText().Length > 32000)
            throw new InvalidOperationException("Os atributos devem ser um objeto JSON e as variações uma lista JSON, dentro do limite do rascunho.");
    }

    private static JsonObject Summary(JsonObject product) => new()
    {
        ["id"] = product["id"]?.DeepClone(), ["name"] = product["name"]?.DeepClone(),
        ["description"] = product["description"]?.DeepClone(),
        ["price"] = (product["sale_price"] ?? product["selling_price"] ?? product["suggested_price"])?.DeepClone(),
        ["stock"] = product["stock_quantity"]?.DeepClone(), ["weightGrams"] = product["weight_grams"]?.DeepClone(),
        ["imageUrl"] = (string.IsNullOrWhiteSpace(product["original_image_url"]?.ToString())
            ? product["image_url"] : product["original_image_url"])?.DeepClone()
    };
}
