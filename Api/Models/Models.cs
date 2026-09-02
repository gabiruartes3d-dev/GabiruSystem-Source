using System.Text.Json.Nodes;
using MongoDB.Bson.Serialization.Attributes;

namespace Gabiru.Api.Models;

public sealed class AppUser
{
    [BsonId]
    public string Id { get; set; } = Guid.NewGuid().ToString("N");
    public DateTime CreatedDate { get; set; } = DateTime.UtcNow;
    public DateTime UpdatedDate { get; set; } = DateTime.UtcNow;
    public required string Email { get; set; }
    [BsonIgnoreIfNull]
    public string? FullName { get; set; }
    [BsonIgnoreIfNull]
    public string? PasswordHash { get; set; }
    [BsonIgnoreIfNull]
    public string? PasswordSalt { get; set; }
    public bool IsVerified { get; set; }
    public bool Disabled { get; set; }
    public string Role { get; set; } = "user";
    [BsonElement("donoDoSAAS")]
    public bool DonoDoSaas { get; set; }
    [BsonIgnoreIfNull]
    public string? CompanyId { get; set; }
    [BsonIgnoreIfNull]
    public string? GoogleSubject { get; set; }
}

public sealed class SystemMigration
{
    [BsonId]
    public required string Id { get; set; }
    public DateTime AppliedAt { get; set; } = DateTime.UtcNow;
}

public sealed class AuthSession
{
    [BsonId]
    public string Id { get; set; } = Guid.NewGuid().ToString("N");
    public required string UserId { get; set; }
    public required string TokenHash { get; set; }
    public DateTime CreatedDate { get; set; } = DateTime.UtcNow;
    public DateTime ExpiresAt { get; set; }
}

public sealed class VerificationCode
{
    [BsonId]
    public string Id { get; set; } = Guid.NewGuid().ToString("N");
    public required string UserId { get; set; }
    public required string CodeHash { get; set; }
    public DateTime ExpiresAt { get; set; }
    [BsonIgnoreIfNull]
    public DateTime? UsedAt { get; set; }
}

public sealed class PasswordResetToken
{
    [BsonId]
    public string Id { get; set; } = Guid.NewGuid().ToString("N");
    public required string UserId { get; set; }
    public required string TokenHash { get; set; }
    public DateTime ExpiresAt { get; set; }
    [BsonIgnoreIfNull]
    public DateTime? UsedAt { get; set; }
}

public sealed class OAuthState
{
    [BsonId]
    public string Id { get; set; } = Guid.NewGuid().ToString("N");
    public required string StateHash { get; set; }
    public required string ReturnUrl { get; set; }
    public DateTime ExpiresAt { get; set; }
}

public sealed class OAuthCompletion
{
    [BsonId]
    public string Id { get; set; } = Guid.NewGuid().ToString("N");
    public required string TicketHash { get; set; }
    public required string UserId { get; set; }
    public DateTime ExpiresAt { get; set; }
    [BsonIgnoreIfNull]
    public DateTime? UsedAt { get; set; }
}

public sealed class SaasPayment
{
    [BsonId]
    public string Id { get; set; } = Guid.NewGuid().ToString("N");
    public required string CompanyId { get; set; }
    public required string UserId { get; set; }
    public required string PlanTier { get; set; }
    public decimal Amount { get; set; }
    public string Status { get; set; } = "PENDING";
    [BsonIgnoreIfNull]
    public string? ProviderPaymentId { get; set; }
    [BsonIgnoreIfNull]
    public string? ProviderCustomerId { get; set; }
    // Identificador da recorrência no Asaas. Cada cobrança mensal possui um
    // identificador próprio, mas permanece vinculada a esta assinatura.
    [BsonIgnoreIfNull]
    public string? ProviderSubscriptionId { get; set; }
    [BsonIgnoreIfNull]
    public string? ProcessedWebhookEventId { get; set; }
    // Chave presente somente enquanto existe uma cobrança pendente. O índice
    // único correspondente impede dois PIX simultâneos para a mesma empresa.
    [BsonIgnoreIfNull]
    public string? PendingKey { get; set; }
    [BsonIgnoreIfNull]
    public DateTime? DueDate { get; set; }
    [BsonIgnoreIfNull]
    public DateTime? PlanExpiresAt { get; set; }
    public DateTime CreatedDate { get; set; } = DateTime.UtcNow;
    public DateTime UpdatedDate { get; set; } = DateTime.UtcNow;
    [BsonIgnoreIfNull]
    public DateTime? PaidAt { get; set; }
    [BsonIgnoreIfNull]
    public DateTime? CancelledAt { get; set; }
}

public sealed class EntityRecord
{
    [BsonId]
    public string Id { get; set; } = Guid.NewGuid().ToString("N");
    public required string EntityName { get; set; }
    [BsonIgnoreIfNull]
    public string? CompanyId { get; set; }
    [BsonIgnoreIfNull]
    public string? CreatedById { get; set; }
    public required string DataJson { get; set; }
    public DateTime CreatedDate { get; set; } = DateTime.UtcNow;
    public DateTime UpdatedDate { get; set; } = DateTime.UtcNow;
    public long Version { get; set; } = 1;
    [BsonIgnoreIfNull]
    public DateTime? DeletedAt { get; set; }
    [BsonIgnoreIfNull]
    public string? ClientMutationId { get; set; }
}

public sealed record RegisterRequest(string Email, string Password);
public sealed record LoginRequest(string Email, string Password);
public sealed record VerifyOtpRequest(string Email, string OtpCode);
public sealed record EmailRequest(string Email);
public sealed record ResetPasswordRequest(string ResetToken, string NewPassword);
public sealed record EntityFilterRequest(JsonObject? Query, string? Sort, int? Limit, int? Skip);
public sealed record OfflineLicenseRequest(string DeviceId);
public sealed record StoreFormatRequest(string CompanyId, string Confirmation);
public sealed record CreateAsaasPixRequest(string PlanTier, string CpfCnpj);
