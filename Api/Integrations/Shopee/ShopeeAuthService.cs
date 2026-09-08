namespace Gabiru.Api.Integrations.Shopee;

// Segredos usam o provedor seguro do ASP.NET (user-secrets/variáveis/Key Vault).
// Não são persistidos em JSON de entidades nem aceitos/devolvidos pelos endpoints.
public sealed class ShopeeAuthService(IConfiguration configuration)
{
    public ShopeeCredentials? Credentials(ShopeeSettings settings)
    {
        var account = configuration.GetSection($"Shopee:Accounts:{settings.CompanyId}");
        // A vinculação impede usar um token de outra loja/ambiente ao editar os IDs na UI.
        if (account.GetValue<long?>("PartnerId") != settings.PartnerId ||
            account.GetValue<long?>("ShopId") != settings.ShopId ||
            account["Environment"] != settings.Environment) return null;
        var key = account["PartnerKey"];
        if (string.IsNullOrWhiteSpace(key)) return null;
        return new ShopeeCredentials(key, account["AccessToken"], account["RefreshToken"],
            DateTimeOffset.TryParse(account["TokenExpiresAt"], out var expiry) ? expiry : null);
    }
}

public sealed class ShopeeCredentials(string partnerKey, string? accessToken, string? refreshToken, DateTimeOffset? expiresAt)
{
    public string PartnerKey { get; } = partnerKey;
    public string? AccessToken { get; } = accessToken;
    public string? RefreshToken { get; } = refreshToken;
    public DateTimeOffset? ExpiresAt { get; } = expiresAt;
    public bool CanTest => !string.IsNullOrWhiteSpace(AccessToken) && ExpiresAt > DateTimeOffset.UtcNow;
    public override string ToString() => "ShopeeCredentials [REDACTED]";
}
