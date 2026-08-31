using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Nodes;
using Gabiru.Api.Data;
using Gabiru.Api.Models;
using MongoDB.Driver;

namespace Gabiru.Api.Services;

public sealed class AuthService(MongoDbContext db)
{
    private const int PasswordIterations = 210_000;

    public async Task<AppUser?> GetCurrentUserAsync(HttpContext context, CancellationToken cancellationToken = default)
    {
        var authorization = context.Request.Headers.Authorization.ToString();
        if (!authorization.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase)) return null;

        var token = authorization[7..].Trim();
        if (token.Length < 32) return null;

        var tokenHash = HashToken(token);
        var session = await db.Sessions.Find(x => x.TokenHash == tokenHash)
            .FirstOrDefaultAsync(cancellationToken);
        if (session is null || session.ExpiresAt <= DateTime.UtcNow) return null;

        var user = await db.Users.Find(x => x.Id == session.UserId).FirstOrDefaultAsync(cancellationToken);
        return user is { Disabled: false } ? user : null;
    }

    public async Task<(string Token, DateTime ExpiresAt)> CreateSessionAsync(
        AppUser user,
        CancellationToken cancellationToken = default)
    {
        var token = Convert.ToBase64String(RandomNumberGenerator.GetBytes(48))
            .TrimEnd('=')
            .Replace('+', '-')
            .Replace('/', '_');
        var expiresAt = DateTime.UtcNow.AddDays(7);
        await db.Sessions.InsertOneAsync(new AuthSession
        {
            UserId = user.Id,
            TokenHash = HashToken(token),
            ExpiresAt = expiresAt
        }, cancellationToken: cancellationToken);
        return (token, expiresAt);
    }

    public async Task RevokeCurrentSessionAsync(HttpContext context, CancellationToken cancellationToken = default)
    {
        var authorization = context.Request.Headers.Authorization.ToString();
        if (!authorization.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase)) return;

        var tokenHash = HashToken(authorization[7..].Trim());
        await db.Sessions.DeleteOneAsync(x => x.TokenHash == tokenHash, cancellationToken);
    }

    public static (string Hash, string Salt) HashPassword(string password)
    {
        var salt = RandomNumberGenerator.GetBytes(24);
        var hash = Rfc2898DeriveBytes.Pbkdf2(
            Encoding.UTF8.GetBytes(password),
            salt,
            PasswordIterations,
            HashAlgorithmName.SHA256,
            32);
        return (Convert.ToBase64String(hash), Convert.ToBase64String(salt));
    }

    public static bool VerifyPassword(AppUser user, string password)
    {
        if (string.IsNullOrWhiteSpace(user.PasswordHash) || string.IsNullOrWhiteSpace(user.PasswordSalt)) return false;
        try
        {
            var expected = Convert.FromBase64String(user.PasswordHash);
            var salt = Convert.FromBase64String(user.PasswordSalt);
            var actual = Rfc2898DeriveBytes.Pbkdf2(
                Encoding.UTF8.GetBytes(password),
                salt,
                PasswordIterations,
                HashAlgorithmName.SHA256,
                expected.Length);
            return CryptographicOperations.FixedTimeEquals(expected, actual);
        }
        catch (FormatException)
        {
            return false;
        }
    }

    public static string HashToken(string value) =>
        Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(value)));

    public static JsonObject ToResponse(AppUser user)
    {
        var companyData = new JsonObject();
        if (user.CompanyId is not null) companyData["company_id"] = user.CompanyId;

        return new JsonObject
        {
            ["id"] = user.Id,
            ["created_date"] = user.CreatedDate.ToString("O"),
            ["updated_date"] = user.UpdatedDate.ToString("O"),
            ["email"] = user.Email,
            ["full_name"] = user.FullName,
            ["disabled"] = user.Disabled,
            ["is_verified"] = user.IsVerified,
            ["is_service"] = false,
            ["role"] = user.Role,
            ["donoDoSAAS"] = user.DonoDoSaas,
            ["company_id"] = user.CompanyId,
            ["data"] = companyData
        };
    }
}
