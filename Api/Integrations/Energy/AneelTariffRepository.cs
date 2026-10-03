using Gabiru.Api.Data;
using MongoDB.Driver;

namespace Gabiru.Api.Integrations.Energy;

public sealed class AneelTariffRepository(MongoDbContext db)
{
    private readonly IMongoCollection<AneelTariff> tariffs = db.ModuleCollection<AneelTariff>("aneel_tariffs");
    private readonly IMongoCollection<AneelTariffImportLog> logs = db.ModuleCollection<AneelTariffImportLog>("aneel_tariff_import_logs");

    public async Task EnsureIndexesAsync(CancellationToken ct)
    {
        await tariffs.Indexes.CreateManyAsync([
            new CreateIndexModel<AneelTariff>(Builders<AneelTariff>.IndexKeys.Ascending(x => x.DistributorCnpj).Ascending(x => x.TariffGroup).Ascending(x => x.Class).Ascending(x => x.Subclass).Ascending(x => x.ValidFrom), new CreateIndexOptions { Name = "ix_aneel_tariff_lookup" }),
            new CreateIndexModel<AneelTariff>(Builders<AneelTariff>.IndexKeys.Ascending(x => x.ValidFrom).Ascending(x => x.ValidUntil), new CreateIndexOptions { Name = "ix_aneel_tariff_validity" })
        ], ct);
    }

    public Task<List<AneelTariff>> CurrentAsync(string cnpj, CancellationToken ct) => tariffs
        .Find(x => x.DistributorCnpj == cnpj && x.IsCurrent && x.ValidFrom <= DateTime.UtcNow && (x.ValidUntil == null || x.ValidUntil >= DateTime.UtcNow.Date))
        .SortBy(x => x.TariffGroup).ThenBy(x => x.Class).ThenBy(x => x.Subclass).ToListAsync(ct);

    public Task<List<AneelTariff>> HistoryAsync(string cnpj, CancellationToken ct) => tariffs
        .Find(x => x.DistributorCnpj == cnpj)
        .SortByDescending(x => x.ValidFrom).Limit(5000).ToListAsync(ct);

    public async Task<int> UpsertAsync(IReadOnlyCollection<AneelTariff> values, CancellationToken ct)
    {
        if (values.Count == 0) return 0;
        var today = DateTime.UtcNow.Date;
        var distributor = values.First().DistributorCnpj;
        await tariffs.UpdateManyAsync(x => x.DistributorCnpj == distributor,
            Builders<AneelTariff>.Update.Set(x => x.IsCurrent, false), cancellationToken: ct);
        foreach (var value in values)
            value.IsCurrent = value.ValidFrom.Date <= today && (value.ValidUntil == null || value.ValidUntil.Value.Date >= today);
        var writes = values.Select(x => new ReplaceOneModel<AneelTariff>(Builders<AneelTariff>.Filter.Eq(y => y.Id, x.Id), x) { IsUpsert = true }).ToArray();
        await tariffs.BulkWriteAsync(writes, new BulkWriteOptions { IsOrdered = false }, ct);
        return values.Count;
    }

    public Task LogAsync(AneelTariffImportLog log, CancellationToken ct) => logs.InsertOneAsync(log, cancellationToken: ct);
    public Task SaveLogAsync(AneelTariffImportLog log, CancellationToken ct) => logs.ReplaceOneAsync(x => x.Id == log.Id, log, cancellationToken: ct);
    public Task<List<AneelTariffImportLog>> LogsAsync(CancellationToken ct) => logs.Find(FilterDefinition<AneelTariffImportLog>.Empty).SortByDescending(x => x.StartedAt).Limit(50).ToListAsync(ct);

    public async Task<AneelTariffImportLog?> LatestSuccessfulImportAsync(string cnpj, CancellationToken ct)
    {
        var matches = await logs.Find(x => x.DistributorCnpj == cnpj && x.Status == "success")
            .SortByDescending(x => x.FinishedAt).Limit(1).ToListAsync(ct);
        return matches.FirstOrDefault();
    }
}
