using System.Net;
using System.Text.Json;
using Gabiru.Api.Integrations;
using Gabiru.Api.Integrations.Marketplaces;
using Gabiru.Api.Integrations.Shopee;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Gabiru.Api.Data;
using Gabiru.Api.Services;
using Microsoft.Extensions.Logging;

static void Check(bool condition, string message)
{
    if (!condition) throw new Exception(message);
    Console.WriteLine($"OK: {message}");
}

static IConfiguration Config(bool enabled) => new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string, string?>
{
    [ExperimentalModule.Flag] = enabled.ToString(),
    ["Shopee:Accounts:company-a:PartnerId"] = "123",
    ["Shopee:Accounts:company-a:ShopId"] = "456",
    ["Shopee:Accounts:company-a:Environment"] = "sandbox",
    ["Shopee:Accounts:company-a:PartnerKey"] = "synthetic-secret-only-for-verification",
    ["Shopee:Accounts:company-a:AccessToken"] = "synthetic-access-token",
    ["Shopee:Accounts:company-a:TokenExpiresAt"] = DateTimeOffset.UtcNow.AddHours(1).ToString("O")
}).Build();

var off = Config(false);
var services = new ServiceCollection();
services.AddExperimentalIntegrations(off);
Check(!services.Any(x => x.ServiceType == typeof(ShopeeClient) || x.ServiceType == typeof(IMarketplaceProvider)), "Flag desligada não registra serviços Shopee");

var settings = new ShopeeSettings { CompanyId = "company-a", PartnerId = 123, ShopId = 456 };
var auth = new ShopeeAuthService(Config(true));
var credentials = auth.Credentials(settings)!;
Check(credentials.CanTest, "Credenciais com identidade coincidente e validade futura disponíveis");
Check(auth.Credentials(new ShopeeSettings { CompanyId = "company-b", PartnerId = 123, ShopId = 456 }) is null, "Empresa B não acessa credenciais da empresa A");
Check(auth.Credentials(new ShopeeSettings { CompanyId = "company-a", PartnerId = 123, ShopId = 789 }) is null, "Trocar Shop ID invalida credenciais");
Check(auth.Credentials(new ShopeeSettings { CompanyId = "company-a", PartnerId = 123, ShopId = 456, Environment = "production" }) is null, "Credenciais sandbox não são usadas em produção");

var handler = new FakeHandler();
using var http = new HttpClient(handler);
var disabled = await new ShopeeClient(http, off).TestAsync(settings, credentials, default);
Check(!disabled.Success && handler.Calls == 0, "Flag desligada impede chamada externa, inclusive no cliente");
var client = new ShopeeClient(http, Config(true));
var expired = await client.TestAsync(settings, new ShopeeCredentials("key", "token", null, DateTimeOffset.UtcNow.AddMinutes(-1)), default);
Check(!expired.Success && handler.Calls == 0, "Token expirado não é enviado");

handler.Body = "{\"shop_name\":\"Loja de teste\",\"error\":\"\"}";
var connected = await client.TestAsync(settings, credentials, default);
Check(connected.Success && handler.Calls == 1, "Consulta manual com resposta efetiva de loja confirma conexão");
Check(handler.LastUri!.Host == "partner.test-stable.shopeemobile.com" && handler.LastUri.AbsolutePath == "/api/v2/shop/get_shop_info", "Destino externo é fixo e de leitura");
handler.Body = "{}";
Check(!(await client.TestAsync(settings, credentials, default)).Success, "HTTP 200 sem dados da loja não simula conexão");
handler.Body = "{\"error\":\"synthetic-access-token\",\"message\":\"synthetic-secret-only-for-verification\"}";
var refused = await client.TestAsync(settings, credentials, default);
Check(!JsonSerializer.Serialize(refused).Contains("synthetic"), "Respostas de erro não propagam dados sensíveis da Shopee");
handler.Body = "não é JSON";
Check((await client.TestAsync(settings, credentials, default)).Code == "invalid_response", "Resposta inválida é tratada no módulo");
Check(ShopeeClient.Sign("key", "The quick brown fox jumps over the lazy dog") ==
    "f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8", "Assinatura HMAC-SHA256 corresponde ao vetor conhecido");

var draft = new ShopeeProductDraft("RASCUNHO", "DESCRIÇÃO", 15.50m, 2, .15m, 10, 5, 3, "", "", "",
    ["https://example.com/image.png"], JsonSerializer.SerializeToElement(new { }), JsonSerializer.SerializeToElement(Array.Empty<object>()));
ShopeeProductService.Validate(draft);
Check(true, "Rascunho aceita campos comerciais ainda incompletos");
foreach (var invalid in new[] { draft with { Price = -1 }, draft with { Stock = -2 },
    draft with { Images = ["http://localhost/private"] }, draft with { Attributes = JsonSerializer.SerializeToElement("invalid") } })
{
    var rejected = false;
    try { ShopeeProductService.Validate(invalid); } catch (InvalidOperationException) { rejected = true; }
    Check(rejected, "Rascunho inválido rejeitado antes de persistir");
}
foreach (var enabled in new[] { false, true })
{
    var builder = WebApplication.CreateBuilder();
    builder.Logging.ClearProviders();
    builder.Configuration.AddInMemoryCollection(new Dictionary<string, string?>
    {
        [ExperimentalModule.Flag] = enabled.ToString(),
        ["ConnectionStrings:MongoDb"] = "mongodb://127.0.0.1:27017"
    });
    builder.WebHost.UseUrls("http://127.0.0.1:0");
    builder.Services.AddSingleton<MongoDbContext>();
    builder.Services.AddScoped<AuthService>();
    builder.Services.AddScoped<EntityService>();
    builder.Services.AddScoped<PlanPolicyService>();
    builder.Services.AddRateLimiter(_ => { });
    builder.Services.AddExperimentalIntegrations(builder.Configuration);
    await using var app = builder.Build();
    app.UseRateLimiter();
    app.MapGet("/core-health", () => "ok");
    app.MapExperimentalIntegrations();
    await app.StartAsync();
    using var browser = new HttpClient { BaseAddress = new Uri(app.Urls.Single()) };
    var response = await browser.GetAsync("/api/integrations/shopee/settings");
    Check(response.StatusCode == (enabled ? HttpStatusCode.Unauthorized : HttpStatusCode.NotFound),
        enabled ? "Rotas Shopee habilitadas exigem autenticação" : "Flag desligada não mapeia rotas Shopee");
    Check((await browser.GetAsync("/api/experimental/features")).StatusCode == HttpStatusCode.Unauthorized,
        "Descoberta não revela funcionalidades sem sessão");
    Check(await browser.GetStringAsync("/core-health") == "ok", "Rotas normais continuam disponíveis");
    await app.StopAsync();
}
Console.WriteLine("Verificação isolada concluída. Sem acesso ao MongoDB e sem chamadas à Shopee real.");

sealed class FakeHandler : HttpMessageHandler
{
    public int Calls { get; private set; }
    public string Body { get; set; } = "{}";
    public Uri? LastUri { get; private set; }
    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
    {
        Calls++;
        LastUri = request.RequestUri;
        return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent(Body) });
    }
}
