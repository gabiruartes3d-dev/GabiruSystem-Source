using System.Globalization;
using System.Text.Json;
using System.Text.Json.Nodes;
using Gabiru.Api.Data;
using Gabiru.Api.Models;
using MongoDB.Driver;

namespace Gabiru.Api.Services;

public sealed class EntityService(MongoDbContext db, PlanPolicyService planPolicy)
{
    private static readonly Dictionary<string, string> AllowedEntities = new(StringComparer.OrdinalIgnoreCase)
    {
        ["AuditLog"] = "AuditLog",
        ["Category"] = "Category",
        ["Client"] = "Client",
        ["Company"] = "Company",
        ["EnergyConfig"] = "EnergyConfig",
        ["Equipment"] = "Equipment",
        ["Filament"] = "Filament",
        // Mantido para que instalações antigas não falhem durante a atualização.
        // A versão atual não cria nem expõe lançamentos no menu.
        ["FinancialEntry"] = "FinancialEntry",
        ["FixedCost"] = "FixedCost",
        ["InventoryItem"] = "InventoryItem",
        ["ShoppingListItem"] = "ShoppingListItem",
        ["MaintenanceTask"] = "MaintenanceTask",
        ["MarketplaceFee"] = "MarketplaceFee",
        ["CustomerOrder"] = "CustomerOrder",
        ["Order"] = "Order",
        ["Printer"] = "Printer",
        ["Product"] = "Product",
        ["ProductKit"] = "ProductKit",
        ["ProductionOrder"] = "ProductionOrder",
        ["Quote"] = "Quote",
        ["QuoteTemplate"] = "QuoteTemplate",
        ["SubscriptionPlan"] = "SubscriptionPlan",
        ["Supply"] = "Supply",
        ["Vendor"] = "Vendor",
        ["Notification"] = "Notification",
        ["Reminder"] = "Reminder",
        ["NotificationPreference"] = "NotificationPreference",
        ["AppVersion"] = "AppVersion"
    };

    public bool TryResolve(string entityName, out string canonicalName) =>
        AllowedEntities.TryGetValue(entityName, out canonicalName!);

    public async Task<IReadOnlyList<JsonObject>> ListAsync(
        string entityName,
        AppUser user,
        JsonObject? filter,
        string? sort,
        int limit,
        int skip,
        CancellationToken cancellationToken)
    {
        if (!await planPolicy.CanAccessAsync(entityName, user, cancellationToken)) return [];
        var mongoFilter = Builders<EntityRecord>.Filter.Eq(x => x.EntityName, entityName);
        if (!string.Equals(entityName, "Company", StringComparison.Ordinal) &&
            !string.Equals(entityName, "SubscriptionPlan", StringComparison.Ordinal) &&
            !string.Equals(entityName, "AppVersion", StringComparison.Ordinal))
        {
            if (user.CompanyId is null) return [];
            mongoFilter &= Builders<EntityRecord>.Filter.Eq(x => x.CompanyId, user.CompanyId);
        }

        mongoFilter &= Builders<EntityRecord>.Filter.Eq(x => x.DeletedAt, null);
        var records = await db.EntityRecords.Find(mongoFilter).ToListAsync(cancellationToken);
        var visible = records.Where(x => CanRead(x, user)).Select(ToResponse);
        if (filter is not null) visible = visible.Where(x => MatchesFilter(x, filter));

        visible = ApplySort(visible, sort);
        return visible.Skip(Math.Max(0, skip)).Take(Math.Clamp(limit, 1, 5000)).ToList();
    }

    public async Task<JsonObject?> GetAsync(string entityName, string id, AppUser user, CancellationToken cancellationToken)
    {
        if (!await planPolicy.CanAccessAsync(entityName, user, cancellationToken)) return null;
        var record = await db.EntityRecords
            .Find(x => x.EntityName == entityName && x.Id == id && x.DeletedAt == null)
            .FirstOrDefaultAsync(cancellationToken);
        return record is not null && CanRead(record, user) ? ToResponse(record) : null;
    }

    public async Task<JsonObject> CreateAsync(
        string entityName,
        JsonObject input,
        AppUser user,
        CancellationToken cancellationToken)
    {
        if (entityName == "AuditLog")
            throw new UnauthorizedAccessException("Registros de auditoria são criados somente pelo sistema.");
        if (entityName == "FinancialEntry")
            throw new InvalidOperationException("Lançamentos financeiros foram removidos do Gabiru System.");
        var requestedId = input["id"]?.ToString();
        var clientMutationId = input["_client_mutation_id"]?.ToString();
        if (!string.IsNullOrWhiteSpace(clientMutationId))
        {
            var existing = await db.EntityRecords
                .Find(x => x.ClientMutationId == clientMutationId)
                .FirstOrDefaultAsync(cancellationToken);
            if (existing is not null && CanRead(existing, user))
            {
                return ToResponse(existing);
            }
        }
        await planPolicy.EnsureCanCreateAsync(entityName, user, cancellationToken);
        var data = CloneWithoutServerFields(input);
        var record = new EntityRecord
        {
            Id = string.IsNullOrWhiteSpace(requestedId) ? Guid.NewGuid().ToString("N") : requestedId,
            EntityName = entityName,
            CreatedById = user.Id,
            ClientMutationId = string.IsNullOrWhiteSpace(clientMutationId) ? null : clientMutationId,
            DataJson = "{}"
        };

        if (entityName == "Company")
        {
            if (user.CompanyId is not null && !user.DonoDoSaas)
                throw new InvalidOperationException("O usuário já pertence a uma empresa.");

            data["members"] = EnsureMember(data["members"], user.Id);
            data["currency"] ??= "BRL";
            data["language"] ??= "pt-BR";
            data["plan_tier"] ??= "free";
            data["access_status"] ??= "active";
            record.CompanyId = record.Id;
        }
        else if (entityName is "SubscriptionPlan" or "AppVersion")
        {
            EnsureSaasOwner(user);
        }
        else
        {
            if (user.CompanyId is null) throw new InvalidOperationException("Conclua o cadastro da empresa antes de criar registros.");
            record.CompanyId = user.CompanyId;
            data["company_id"] = user.CompanyId;
        }

        if (entityName == "CustomerOrder")
        {
            SetDefaultText(data, "order_number", $"PED-{DateTime.UtcNow:yyyyMMdd}-{Random.Shared.Next(1000, 10000)}");
            SetDefaultText(data, "received_date", DateTime.UtcNow.ToString("yyyy-MM-dd"));
            SetDefaultText(data, "status", "received");
            SetDefaultText(data, "priority", "normal");
            SetDefaultText(data, "payment_status", "pending");
        }
        else if (entityName == "Order")
        {
            ValidateCreditSale(data);
        }

        record.DataJson = data.ToJsonString();
        await db.EntityRecords.InsertOneAsync(record, cancellationToken: cancellationToken);
        await WriteAuditAsync(record, "create", user, data, cancellationToken);
        return ToResponse(record);
    }

    public async Task<JsonObject?> UpdateAsync(
        string entityName,
        string id,
        JsonObject input,
        AppUser user,
        CancellationToken cancellationToken)
    {
        if (entityName == "AuditLog")
            throw new UnauthorizedAccessException("Registros de auditoria não podem ser alterados.");
        var record = await db.EntityRecords
            .Find(x => x.EntityName == entityName && x.Id == id && x.DeletedAt == null)
            .FirstOrDefaultAsync(cancellationToken);
        if (record is null || !CanWrite(record, user)) return null;
        if (entityName is "SubscriptionPlan" or "AppVersion") EnsureSaasOwner(user);
        await planPolicy.EnsureCanModifyAsync(entityName, user, cancellationToken);

        var clientMutationId = input["_client_mutation_id"]?.ToString();
        if (!string.IsNullOrWhiteSpace(clientMutationId) &&
            string.Equals(record.ClientMutationId, clientMutationId, StringComparison.Ordinal))
            return ToResponse(record);

        var baseVersion = input["_base_version"]?.GetValue<long?>();
        if (baseVersion is not null && baseVersion.Value != record.Version)
            throw new EntityConflictException(ToResponse(record));

        var data = ParseData(record);
        var patch = CloneWithoutServerFields(input);
        var isSaasOwner = user.DonoDoSaas;
        foreach (var pair in patch)
        {
            if (pair.Key == "company_id") continue;
            if (entityName == "Company" && !isSaasOwner && pair.Key is "members" or "access_status" or "plan_tier") continue;
            data[pair.Key] = pair.Value?.DeepClone();
        }

        if (entityName == "Company" && isSaasOwner && patch["plan_tier"] is not null)
        {
            data["plan_tier"] = PlanCatalog.Normalize(patch["plan_tier"]?.ToString());
        }

        if (entityName == "Company" && isSaasOwner)
        {
            var selectedPlan = PlanCatalog.Get(data["plan_tier"]?.ToString());
            var memberCount = (data["members"] as JsonArray)?.Count ?? 0;
            if (selectedPlan.MaxUsers is int maxUsers && memberCount > maxUsers)
            {
                throw new PlanRestrictionException(
                    $"O plano {selectedPlan.Name} permite até {maxUsers} usuário(s). " +
                    $"A empresa possui {memberCount}. Remova membros antes de alterar o plano.");
            }
        }

        if (entityName == "Company" && !isSaasOwner)
        {
            data["members"] = EnsureMember(data["members"], user.Id);
        }
        if (record.CompanyId is not null && entityName != "Company") data["company_id"] = record.CompanyId;
        if (entityName == "Order") ValidateCreditSale(data);

        record.DataJson = data.ToJsonString();
        record.UpdatedDate = DateTime.UtcNow;
        record.Version++;
        record.ClientMutationId = input["_client_mutation_id"]?.ToString() ?? record.ClientMutationId;
        await db.EntityRecords.ReplaceOneAsync(x => x.Id == record.Id, record, cancellationToken: cancellationToken);
        if (entityName == "Supply" && patch.ContainsKey("cost_per_unit"))
        {
            await RepriceProductsForSupplyAsync(record, data, cancellationToken);
        }
        await WriteAuditAsync(record, "update", user, patch, cancellationToken);
        return ToResponse(record);
    }

    private async Task RepriceProductsForSupplyAsync(
        EntityRecord supplyRecord,
        JsonObject supply,
        CancellationToken cancellationToken)
    {
        if (supplyRecord.CompanyId is null) return;

        var sourceUnit = supply["unit"]?.ToString() ?? "un";
        var productUnit = sourceUnit switch { "kg" => "g", "L" => "ml", _ => sourceUnit };
        var rawCost = ReadDecimal(supply["cost_per_unit"]);
        var unitCost = sourceUnit is "kg" or "L" ? rawCost / 1000m : rawCost;
        var products = await db.EntityRecords.Find(x =>
                x.EntityName == "Product" && x.CompanyId == supplyRecord.CompanyId && x.DeletedAt == null)
            .ToListAsync(cancellationToken);
        var changed = new List<WriteModel<EntityRecord>>();

        foreach (var productRecord in products)
        {
            var product = ParseData(productRecord);
            var unitMaterialsChanged = RepriceMaterialArray(
                product["materials"] as JsonArray, supplyRecord.Id, productUnit, unitCost);
            var batchMaterialsChanged = RepriceMaterialArray(
                product["batch_materials"] as JsonArray, supplyRecord.Id, productUnit, unitCost);
            if (!unitMaterialsChanged && !batchMaterialsChanged) continue;

            if (unitMaterialsChanged)
            {
                var newMaterialTotal = SumMaterialCosts(product["materials"] as JsonArray);
                var oldMaterialTotal = ReadDecimal(product["total_material_cost"]);
                product["total_material_cost"] = Round2(newMaterialTotal);
                product["total_production_cost"] = Round2(
                    Math.Max(0m, ReadDecimal(product["total_production_cost"]) - oldMaterialTotal) + newMaterialTotal);
                product["suggested_price"] = Round2(
                    ReadDecimal(product["total_production_cost"]) * (1m + ReadDecimal(product["margin_percent"]) / 100m));
            }

            if (batchMaterialsChanged)
            {
                var newBatchMaterialTotal = SumMaterialCosts(product["batch_materials"] as JsonArray);
                var oldBatchMaterialTotal = ReadDecimal(product["batch_total_material_cost"]);
                product["batch_total_material_cost"] = Round2(newBatchMaterialTotal);
                product["batch_total_production_cost"] = Round2(
                    Math.Max(0m, ReadDecimal(product["batch_total_production_cost"]) - oldBatchMaterialTotal) + newBatchMaterialTotal);
                product["batch_suggested_price"] = Round2(
                    ReadDecimal(product["batch_total_production_cost"]) * (1m + ReadDecimal(product["margin_percent"]) / 100m));
            }

            productRecord.DataJson = product.ToJsonString();
            productRecord.UpdatedDate = DateTime.UtcNow;
            productRecord.Version++;
            changed.Add(new ReplaceOneModel<EntityRecord>(
                Builders<EntityRecord>.Filter.Eq(x => x.Id, productRecord.Id), productRecord));
        }

        if (changed.Count > 0)
            await db.EntityRecords.BulkWriteAsync(changed, cancellationToken: cancellationToken);
    }

    private static bool RepriceMaterialArray(
        JsonArray? materials,
        string supplyId,
        string productUnit,
        decimal costPerProductUnit)
    {
        if (materials is null) return false;
        var changed = false;
        foreach (var node in materials)
        {
            if (node is not JsonObject material || material["supply_id"]?.ToString() != supplyId) continue;
            if (material["unit"]?.ToString() != productUnit) continue;
            var total = Round2(ReadDecimal(material["quantity"]) * costPerProductUnit);
            material["cost_per_unit"] = costPerProductUnit;
            material["total_cost"] = total;
            changed = true;
        }
        return changed;
    }

    private static decimal SumMaterialCosts(JsonArray? materials) =>
        materials?.OfType<JsonObject>().Sum(x => ReadDecimal(x["total_cost"])) ?? 0m;

    private static decimal ReadDecimal(JsonNode? node)
    {
        if (node is JsonValue value)
        {
            if (value.TryGetValue<decimal>(out var decimalValue)) return decimalValue;
            if (value.TryGetValue<double>(out var doubleValue)) return Convert.ToDecimal(doubleValue);
            if (value.TryGetValue<long>(out var longValue)) return longValue;
        }
        return decimal.TryParse(node?.ToString(), NumberStyles.Number, CultureInfo.InvariantCulture, out var parsed)
            ? parsed
            : 0m;
    }

    private static decimal Round2(decimal value) => Math.Round(value, 2, MidpointRounding.AwayFromZero);

    public async Task<bool> DeleteAsync(string entityName, string id, AppUser user, CancellationToken cancellationToken)
    {
        if (entityName == "AuditLog")
            throw new UnauthorizedAccessException("Registros de auditoria não podem ser excluídos.");
        var record = await db.EntityRecords
            .Find(x => x.EntityName == entityName && x.Id == id && x.DeletedAt == null)
            .FirstOrDefaultAsync(cancellationToken);
        if (record is null || !CanWrite(record, user)) return false;
        if (entityName is "Company" or "SubscriptionPlan" or "AppVersion") EnsureSaasOwner(user);

        // Uma exclusão solicitada pelo usuário não fica como dado oculto: o
        // registro é removido definitivamente. A trilha de auditoria abaixo
        // preserva o evento sem manter o conteúdo operacional no banco.
        var snapshot = ParseData(record);
        await db.EntityRecords.DeleteOneAsync(
            x => x.Id == record.Id,
            cancellationToken: cancellationToken);
        await WriteAuditAsync(record, "delete", user, snapshot, cancellationToken);
        return true;
    }

    public async Task<bool> FieldValueExistsAsync(
        string entityName,
        string fieldName,
        string value,
        AppUser user,
        CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(value)) return false;

        var mongoFilter = Builders<EntityRecord>.Filter.Eq(x => x.EntityName, entityName);
        if (!string.Equals(entityName, "Company", StringComparison.Ordinal) &&
            !string.Equals(entityName, "SubscriptionPlan", StringComparison.Ordinal))
        {
            if (user.CompanyId is null) return false;
            mongoFilter &= Builders<EntityRecord>.Filter.Eq(x => x.CompanyId, user.CompanyId);
        }

        mongoFilter &= Builders<EntityRecord>.Filter.Eq(x => x.DeletedAt, null);
        var records = await db.EntityRecords.Find(mongoFilter).ToListAsync(cancellationToken);
        return records
            .Where(x => CanRead(x, user))
            .Any(x => string.Equals(
                ParseData(x)[fieldName]?.ToString(),
                value,
                StringComparison.OrdinalIgnoreCase));
    }

    public async Task<bool> UserCanJoinCompanyAsync(string companyId, AppUser user, CancellationToken cancellationToken)
    {
        var company = await db.EntityRecords
            .Find(x => x.EntityName == "Company" && x.Id == companyId)
            .FirstOrDefaultAsync(cancellationToken);
        return company is not null && CanRead(company, user);
    }

    public async Task<IReadOnlyList<JsonObject>> ChangesAsync(
        AppUser user,
        DateTime since,
        CancellationToken cancellationToken)
    {
        if (user.CompanyId is null) return [];
        var plan = await planPolicy.GetForUserAsync(user, cancellationToken);
        var accessibleEntities = new HashSet<string>(StringComparer.Ordinal);
        foreach (var entityName in AllowedEntities.Values.Distinct(StringComparer.Ordinal))
        {
            if (user.DonoDoSaas || PlanPolicyService.CanAccess(plan, entityName))
                accessibleEntities.Add(entityName);
        }
        var records = await db.EntityRecords
            .Find(x => x.CompanyId == user.CompanyId && x.UpdatedDate > since)
            .SortBy(x => x.UpdatedDate)
            .Limit(5000)
            .ToListAsync(cancellationToken);
        return records.Where(x => accessibleEntities.Contains(x.EntityName) && CanRead(x, user)).Select(record =>
        {
            var response = ToResponse(record);
            response["entity"] = record.EntityName;
            return response;
        }).ToList();
    }

    private bool CanRead(EntityRecord record, AppUser user)
    {
        if (record.EntityName is "SubscriptionPlan" or "AppVersion") return user.DonoDoSaas;
        if (record.EntityName == "Company")
        {
            if (user.DonoDoSaas) return true;
            var members = ParseData(record)["members"] as JsonArray;
            return members?.Any(x => string.Equals(x?.GetValue<string>(), user.Id, StringComparison.Ordinal)) == true;
        }
        return user.CompanyId is not null && record.CompanyId == user.CompanyId;
    }

    private bool CanWrite(EntityRecord record, AppUser user) => CanRead(record, user);

    private async Task WriteAuditAsync(
        EntityRecord source,
        string action,
        AppUser user,
        JsonObject changes,
        CancellationToken cancellationToken)
    {
        if (source.EntityName == "AuditLog" || string.IsNullOrWhiteSpace(source.CompanyId)) return;

        var now = DateTime.UtcNow;
        var data = new JsonObject
        {
            ["company_id"] = source.CompanyId,
            ["entity"] = source.EntityName,
            ["entity_id"] = source.Id,
            ["action"] = action,
            ["user_email"] = user.Email,
            ["changes"] = changes.ToJsonString(),
            ["timestamp"] = now.ToString("O")
        };
        await db.EntityRecords.InsertOneAsync(new EntityRecord
        {
            EntityName = "AuditLog",
            CompanyId = source.CompanyId,
            CreatedById = user.Id,
            CreatedDate = now,
            UpdatedDate = now,
            DataJson = data.ToJsonString()
        }, cancellationToken: cancellationToken);
    }

    private static bool IsCreditSale(JsonObject data) =>
        string.Equals(data["payment_method"]?.ToString(), "fiado", StringComparison.OrdinalIgnoreCase);

    private static void ValidateCreditSale(JsonObject data)
    {
        if (!IsCreditSale(data)) return;
        if (string.IsNullOrWhiteSpace(data["client_id"]?.ToString()) ||
            string.IsNullOrWhiteSpace(data["client_name"]?.ToString()))
            throw new InvalidOperationException("Selecione o cliente que ficará devendo na venda fiada.");
        if (CreditSaleTotal(data) <= 0)
            throw new InvalidOperationException("O valor da venda fiada deve ser maior que zero.");
        SetDefaultText(data, "credit_due_date", DateTime.UtcNow.AddDays(30).ToString("yyyy-MM-dd"));
    }

    private static decimal CreditSaleTotal(JsonObject data)
    {
        var node = data["total_price"] ?? data["total_value"] ?? data["total"];
        if (node is JsonValue value)
        {
            if (value.TryGetValue<decimal>(out var decimalValue)) return decimalValue;
            if (value.TryGetValue<double>(out var doubleValue)) return Convert.ToDecimal(doubleValue);
            if (value.TryGetValue<long>(out var longValue)) return longValue;
        }
        return decimal.TryParse(
            node?.ToString(),
            NumberStyles.Number,
            CultureInfo.InvariantCulture,
            out var parsed)
            ? parsed
            : 0;
    }

    private static JsonObject ToResponse(EntityRecord record)
    {
        var data = ParseData(record);
        data["id"] = record.Id;
        data["created_date"] = record.CreatedDate.ToString("O");
        data["updated_date"] = record.UpdatedDate.ToString("O");
        data["created_by_id"] = record.CreatedById;
        data["version"] = record.Version;
        if (record.DeletedAt is not null) data["_deleted"] = true;
        return data;
    }

    private static JsonObject ParseData(EntityRecord record) =>
        JsonNode.Parse(record.DataJson) as JsonObject ?? new JsonObject();

    private static JsonObject CloneWithoutServerFields(JsonObject input)
    {
        var clone = input.DeepClone().AsObject();
        foreach (var field in new[] { "id", "created_date", "updated_date", "created_by", "created_by_id", "is_sample", "version", "_deleted", "_base_version", "_client_mutation_id", "_pending_sync" })
            clone.Remove(field);
        return clone;
    }

    private static JsonArray EnsureMember(JsonNode? node, string userId)
    {
        var members = node?.DeepClone() as JsonArray ?? [];
        if (!members.Any(x => string.Equals(x?.GetValue<string>(), userId, StringComparison.Ordinal))) members.Add(userId);
        return members;
    }

    private static bool MatchesFilter(JsonObject item, JsonObject filter) =>
        filter.All(pair => NodeEquals(item[pair.Key], pair.Value));

    private static bool NodeEquals(JsonNode? actual, JsonNode? expected)
    {
        if (actual is JsonArray array && expected is not JsonArray)
            return array.Any(x => NodeEquals(x, expected));
        return JsonNode.DeepEquals(actual, expected);
    }

    private static IEnumerable<JsonObject> ApplySort(IEnumerable<JsonObject> source, string? sort)
    {
        var normalizedSort = string.IsNullOrWhiteSpace(sort)
            ? "-created_date"
            : sort;
        var descending = normalizedSort.StartsWith('-');
        var field = normalizedSort.TrimStart('-', '+');
        Func<JsonObject, string> key = item => SortValue(item[field]);
        return descending
            ? source.OrderByDescending(key, StringComparer.OrdinalIgnoreCase)
            : source.OrderBy(key, StringComparer.OrdinalIgnoreCase);
    }

    private static string SortValue(JsonNode? node)
    {
        if (node is null) return string.Empty;
        if (node is JsonValue value && value.TryGetValue<decimal>(out var number))
            return number.ToString("00000000000000000000.0000000000", CultureInfo.InvariantCulture);
        return node.ToString();
    }

    private static void SetDefaultText(JsonObject data, string key, string value)
    {
        if (string.IsNullOrWhiteSpace(data[key]?.ToString())) data[key] = value;
    }

    private static void EnsureSaasOwner(AppUser user)
    {
        if (!user.DonoDoSaas)
            throw new UnauthorizedAccessException("Apenas o dono do SaaS pode executar esta operação.");
    }
}

public sealed class EntityConflictException(JsonObject currentRecord) : Exception("O registro foi alterado em outro dispositivo.")
{
    public JsonObject CurrentRecord { get; } = currentRecord;
}
