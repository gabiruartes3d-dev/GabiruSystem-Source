using System.Text.Json.Nodes;
using Gabiru.Api.Data;
using Gabiru.Api.Models;
using MongoDB.Driver;

namespace Gabiru.Api.Services;

public static class PlanFeatures
{
    public const string Orders = "orders";
    public const string Production = "production";
    public const string Financial = "financial";
    public const string Vendors = "vendors";
    public const string Kits = "kits";
    public const string Marketplace = "marketplace";
    public const string Reports = "reports";
    public const string Audit = "audit";
    public const string LocalOfflineMode = "localOfflineMode";
}

public sealed record PlanDefinition(
    string Tier,
    string Name,
    decimal MonthlyPrice,
    int? MaxUsers,
    IReadOnlySet<string> Features,
    IReadOnlyDictionary<string, long> EntityLimits);

public static class PlanCatalog
{
    private static readonly IReadOnlySet<string> StarterFeatures = new HashSet<string>(StringComparer.Ordinal)
    {
        PlanFeatures.Orders,
        PlanFeatures.Production,
        PlanFeatures.Financial,
        PlanFeatures.Vendors
    };

    private static readonly IReadOnlySet<string> ProFeatures = new HashSet<string>(StarterFeatures, StringComparer.Ordinal)
    {
        PlanFeatures.Kits,
        PlanFeatures.Marketplace,
        PlanFeatures.Reports,
        PlanFeatures.Audit,
        PlanFeatures.LocalOfflineMode
    };

    public static readonly IReadOnlyDictionary<string, PlanDefinition> All =
        new Dictionary<string, PlanDefinition>(StringComparer.OrdinalIgnoreCase)
        {
            ["free"] = new(
                "free",
                "Gratuito",
                0m,
                1,
                new HashSet<string>(StringComparer.Ordinal),
                new Dictionary<string, long>(StringComparer.Ordinal)
                {
                    ["Product"] = 10,
                    ["Client"] = 25,
                    ["Equipment"] = 1,
                    ["Printer"] = 1,
                    ["Quote"] = 30
                }),
            ["starter"] = new(
                "starter",
                "Starter",
                49.90m,
                3,
                StarterFeatures,
                new Dictionary<string, long>(StringComparer.Ordinal)
                {
                    ["Product"] = 100,
                    ["Client"] = 250,
                    ["Equipment"] = 3,
                    ["Printer"] = 3,
                    ["Quote"] = 500,
                    ["CustomerOrder"] = 250,
                    ["Order"] = 250,
                    ["ProductionOrder"] = 250
                }),
            ["pro"] = new(
                "pro",
                "Profissional",
                99.90m,
                5,
                ProFeatures,
                new Dictionary<string, long>(StringComparer.Ordinal)
                {
                    ["Equipment"] = 5,
                    ["Printer"] = 5
                }),
            ["enterprise"] = new(
                "enterprise",
                "Enterprise",
                249.90m,
                null,
                ProFeatures,
                new Dictionary<string, long>(StringComparer.Ordinal))
        };

    public static string Normalize(string? tier) =>
        string.Equals(tier, "premium", StringComparison.OrdinalIgnoreCase)
            ? "pro"
            : All.ContainsKey(tier ?? string.Empty)
                ? tier!.ToLowerInvariant()
                : "free";

    public static PlanDefinition Get(string? tier) => All[Normalize(tier)];

    public static string? RequiredFeature(string entityName) => entityName switch
    {
        "CustomerOrder" or "Order" => PlanFeatures.Orders,
        "ProductionOrder" or "MaintenanceTask" => PlanFeatures.Production,
        "FinancialEntry" => PlanFeatures.Financial,
        "Vendor" => PlanFeatures.Vendors,
        "ProductKit" => PlanFeatures.Kits,
        "MarketplaceFee" => PlanFeatures.Marketplace,
        "AuditLog" => PlanFeatures.Audit,
        _ => null
    };
}

public sealed class PlanPolicyService(MongoDbContext db)
{
    public async Task<bool> CanAccessAsync(
        string entityName,
        AppUser user,
        CancellationToken cancellationToken)
    {
        if (user.DonoDoSaas || entityName is "Company" or "SubscriptionPlan" or "AppVersion") return true;
        var plan = await GetForUserAsync(user, cancellationToken);
        return CanAccess(plan, entityName);
    }

    public static bool CanAccess(PlanDefinition plan, string entityName)
    {
        var required = PlanCatalog.RequiredFeature(entityName);
        return required is null || plan.Features.Contains(required);
    }

    public async Task<PlanDefinition> GetForUserAsync(
        AppUser user,
        CancellationToken cancellationToken)
    {
        if (user.DonoDoSaas) return PlanCatalog.All["enterprise"];
        if (string.IsNullOrWhiteSpace(user.CompanyId)) return PlanCatalog.All["free"];

        var company = await db.EntityRecords
            .Find(x => x.EntityName == "Company" && x.Id == user.CompanyId && x.DeletedAt == null)
            .FirstOrDefaultAsync(cancellationToken);
        var data = company is null ? null : JsonNode.Parse(company.DataJson) as JsonObject;
        var paidTier = PlanCatalog.Normalize(data?["plan_tier"]?.ToString());
        if (paidTier != "free" &&
            DateTime.TryParse(data?["plan_expires_at"]?.ToString(), out var expiresAt) &&
            expiresAt.ToUniversalTime() <= DateTime.UtcNow)
            return PlanCatalog.All["free"];
        return PlanCatalog.Get(paidTier);
    }

    public async Task EnsureCanCreateAsync(
        string entityName,
        AppUser user,
        CancellationToken cancellationToken)
    {
        if (user.DonoDoSaas || entityName is "Company" or "SubscriptionPlan" or "AppVersion") return;
        if (string.IsNullOrWhiteSpace(user.CompanyId)) return;

        var plan = await GetForUserAsync(user, cancellationToken);
        EnsureFeature(plan, entityName);

        if (!plan.EntityLimits.TryGetValue(entityName, out var limit)) return;
        var count = await db.EntityRecords.CountDocumentsAsync(
            x => x.EntityName == entityName &&
                 x.CompanyId == user.CompanyId &&
                 x.DeletedAt == null,
            cancellationToken: cancellationToken);
        if (count >= limit)
        {
            throw new PlanRestrictionException(
                $"O plano {plan.Name} permite até {limit} registro(s) de {EntityLabel(entityName)}. " +
                "Altere o plano para continuar cadastrando.");
        }
    }

    public async Task EnsureCanModifyAsync(
        string entityName,
        AppUser user,
        CancellationToken cancellationToken)
    {
        if (user.DonoDoSaas || entityName is "Company" or "SubscriptionPlan" or "AppVersion") return;
        var plan = await GetForUserAsync(user, cancellationToken);
        EnsureFeature(plan, entityName);
    }

    private static void EnsureFeature(PlanDefinition plan, string entityName)
    {
        var required = PlanCatalog.RequiredFeature(entityName);
        if (required is null || plan.Features.Contains(required)) return;
        throw new PlanRestrictionException(
            $"{EntityLabel(entityName)} não está disponível no plano {plan.Name}. " +
            "Altere o plano para usar este recurso.");
    }

    private static string EntityLabel(string entityName) => entityName switch
    {
        "Product" => "produtos",
        "Client" => "clientes",
        "Equipment" or "Printer" => "equipamentos",
        "Quote" => "orçamentos",
        "CustomerOrder" => "pedidos",
        "Order" => "vendas",
        "ProductionOrder" => "ordens de produção",
        "MaintenanceTask" => "manutenções",
        "FinancialEntry" => "lançamentos financeiros",
        "Vendor" => "vendedores",
        "ProductKit" => "kits",
        "MarketplaceFee" => "taxas de marketplace",
        "AuditLog" => "auditoria",
        _ => "itens"
    };
}

public sealed class PlanRestrictionException(string message) : Exception(message);
