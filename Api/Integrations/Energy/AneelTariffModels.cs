using MongoDB.Bson.Serialization.Attributes;

namespace Gabiru.Api.Integrations.Energy;

public sealed class AneelTariff
{
    [BsonId] public required string Id { get; set; }
    public required string DistributorCnpj { get; set; }
    public required string Distributor { get; set; }
    public string? State { get; set; }
    public string? Municipality { get; set; }
    public required string TariffGroup { get; set; }
    public required string Class { get; set; }
    public string? Subclass { get; set; }
    public required string Modality { get; set; }
    public required string BaseTariff { get; set; }
    public string? Detail { get; set; }
    public string? TimeSlot { get; set; }
    public decimal TusdPerKwh { get; set; }
    public decimal TePerKwh { get; set; }
    public decimal TotalPerKwh { get; set; }
    public required string Unit { get; set; }
    public DateTime ValidFrom { get; set; }
    public DateTime? ValidUntil { get; set; }
    public bool IsCurrent { get; set; }
    public string? Resolution { get; set; }
    public required string Source { get; set; }
    public required string SourceUrl { get; set; }
    public DateTime? SourceGeneratedAt { get; set; }
    public DateTime ImportedAt { get; set; } = DateTime.UtcNow;
}

public sealed class AneelTariffImportLog
{
    [BsonId] public string Id { get; set; } = Guid.NewGuid().ToString("N");
    public required string ActorId { get; set; }
    public required string DistributorCnpj { get; set; }
    public DateTime StartedAt { get; set; } = DateTime.UtcNow;
    public DateTime? FinishedAt { get; set; }
    public string Status { get; set; } = "running";
    public int Imported { get; set; }
    public string? Error { get; set; }
}

public sealed record AneelDistributor(string Cnpj, string Name);
public sealed record AneelTariffImportRequest(string Cnpj);
public sealed record AneelTariffImportResult(int Imported, bool SkippedRecent);
