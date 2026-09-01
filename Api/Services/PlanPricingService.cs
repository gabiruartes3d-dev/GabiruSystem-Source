using System.Text.Json.Nodes;
using Gabiru.Api.Data;
using Gabiru.Api.Models;
using MongoDB.Driver;

namespace Gabiru.Api.Services;

public sealed record PlanPrice(decimal ListPrice, decimal Discount, decimal FinalPrice, string? DiscountLabel, bool Available);

public sealed class PlanPricingService(MongoDbContext db)
{
    public async Task<PlanPrice> GetAsync(string? tier, CancellationToken cancellationToken)
    {
        var records = await db.EntityRecords
            .Find(x => x.EntityName == "SubscriptionPlan" && x.DeletedAt == null)
            .ToListAsync(cancellationToken);
        return Get(PlanCatalog.Get(tier), records);
    }

    public async Task<IReadOnlyDictionary<string, PlanPrice>> GetAllAsync(CancellationToken cancellationToken)
    {
        var records = await db.EntityRecords
            .Find(x => x.EntityName == "SubscriptionPlan" && x.DeletedAt == null)
            .ToListAsync(cancellationToken);
        return PlanCatalog.All.Values.ToDictionary(plan => plan.Tier, plan => Get(plan, records));
    }

    private static PlanPrice Get(PlanDefinition plan, IReadOnlyCollection<EntityRecord> records)
    {
        var data = records
            .Select(x => JsonNode.Parse(x.DataJson) as JsonObject)
            .FirstOrDefault(x => string.Equals(x?["tier"]?.ToString(), plan.Tier, StringComparison.OrdinalIgnoreCase));
        if (data is null) return new PlanPrice(plan.MonthlyPrice, 0m, plan.MonthlyPrice, null, true);
        if (data["active"]?.GetValue<bool?>() == false)
            return new PlanPrice(plan.MonthlyPrice, 0m, plan.MonthlyPrice, null, false);

        var list = Decimal(data["monthly_price"], plan.MonthlyPrice);
        var percent = Math.Clamp(Decimal(data["discount_percent"], 0m), 0m, 100m);
        var fixedDiscount = Math.Max(0m, Decimal(data["discount_value"], 0m));
        var discount = Math.Min(list, Math.Round(list * percent / 100m + fixedDiscount, 2));
        return new PlanPrice(list, discount, list - discount, data["discount_label"]?.ToString().Trim(), true);
    }

    private static decimal Decimal(JsonNode? value, decimal fallback) =>
        decimal.TryParse(value?.ToString(), System.Globalization.NumberStyles.Number,
            System.Globalization.CultureInfo.InvariantCulture, out var parsed) ? parsed : fallback;
}
