using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace Gabiru.Api.Services;

public sealed class OfflineLicenseService(IConfiguration configuration)
{
    public string Issue(string userId, string companyId, string deviceId, DateTime expiresAt)
    {
        var encodedKey = configuration["OfflineLicense:PrivateKeyPkcs8"];
        if (string.IsNullOrWhiteSpace(encodedKey))
            throw new InvalidOperationException("A emissão de licença offline ainda não foi configurada.");

        var header = Base64Url(Encoding.UTF8.GetBytes("{\"alg\":\"RS256\",\"typ\":\"GABIRU-LICENSE\",\"v\":1}"));
        var payload = Base64Url(JsonSerializer.SerializeToUtf8Bytes(new
        {
            sub = userId,
            company_id = companyId,
            device_id = deviceId,
            entitlements = new[] { "localOfflineMode" },
            issued_at = DateTime.UtcNow,
            expires_at = expiresAt
        }));
        var signingInput = $"{header}.{payload}";
        using var rsa = RSA.Create();
        rsa.ImportPkcs8PrivateKey(Convert.FromBase64String(encodedKey), out _);
        var signature = rsa.SignData(
            Encoding.ASCII.GetBytes(signingInput),
            HashAlgorithmName.SHA256,
            RSASignaturePadding.Pkcs1);
        return $"{signingInput}.{Base64Url(signature)}";
    }

    private static string Base64Url(byte[] value) => Convert.ToBase64String(value)
        .TrimEnd('=')
        .Replace('+', '-')
        .Replace('/', '_');
}
