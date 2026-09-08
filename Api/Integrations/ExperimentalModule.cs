using Gabiru.Api.Integrations.Marketplaces;
using Gabiru.Api.Integrations.Shopee;
using Gabiru.Api.Models;
using Gabiru.Api.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Http.Features;
using MongoDB.Driver;
using System.Threading.RateLimiting;

namespace Gabiru.Api.Integrations;

public static class ExperimentalModule
{
    public const string Flag = "ExperimentalFeatures:ShopeeIntegration";

    public static IServiceCollection AddExperimentalIntegrations(this IServiceCollection services, IConfiguration configuration)
    {
        if (!configuration.GetValue<bool>(Flag)) return services;
        services.AddScoped<ShopeeRepository>();
        services.AddScoped<ShopeeAuthService>();
        services.AddScoped<ShopeeProductService>();
        services.AddScoped<ShopeeProvider>();
        services.AddScoped<IMarketplaceProvider>(provider => provider.GetRequiredService<ShopeeProvider>());
        services.AddHttpClient<ShopeeClient>(client => client.Timeout = TimeSpan.FromSeconds(10))
            // Tokens Shopee estão na query string: remover logging automático de URLs.
            .RemoveAllLoggers()
            .ConfigurePrimaryHttpMessageHandler(() => new HttpClientHandler { AllowAutoRedirect = false });
        services.AddRateLimiter(options => options.AddPolicy("shopee-experimental", context =>
            RateLimitPartition.GetFixedWindowLimiter(context.Connection.RemoteIpAddress?.ToString() ?? "unknown", _ =>
                new FixedWindowRateLimiterOptions { PermitLimit = 60, Window = TimeSpan.FromMinutes(1), QueueLimit = 0 })));
        return services;
    }

    public static void MapExperimentalIntegrations(this WebApplication app)
    {
        // Descoberta permanece disponível mesmo com todas as integrações desligadas.
        app.MapGet("/api/experimental/features", async (HttpContext context, AuthService auth, CancellationToken ct) =>
        {
            var user = await auth.GetCurrentUserAsync(context, ct);
            if (user is null) return Results.Json(new { message = "Autenticação necessária." }, statusCode: 401);
            context.Response.Headers.CacheControl = "no-store";
            return Results.Ok(new { shopeeIntegration = app.Configuration.GetValue<bool>(Flag) && !string.IsNullOrWhiteSpace(user.CompanyId) && user.IsVerified });
        });
        if (!app.Configuration.GetValue<bool>(Flag)) return;

        // Limite antes do binding JSON, inclusive em requests chunked.
        app.UseWhen(context => context.Request.Path.StartsWithSegments("/api/integrations/shopee"), branch =>
            branch.Use(async (context, next) =>
            {
                const long maxBody = 128 * 1024;
                if (context.Request.ContentLength > maxBody)
                {
                    context.Response.StatusCode = StatusCodes.Status413PayloadTooLarge;
                    await context.Response.WriteAsJsonAsync(new { message = "O rascunho excede o tamanho permitido." });
                    return;
                }
                var limit = context.Features.Get<IHttpMaxRequestBodySizeFeature>();
                if (limit is { IsReadOnly: false }) limit.MaxRequestBodySize = maxBody;
                await next();
            }));

        var group = app.MapGroup("/api/integrations/shopee")
            .RequireRateLimiting("shopee-experimental")
            .WithMetadata(new RequestSizeLimitAttribute(128 * 1024));
        group.AddEndpointFilter(async (invocation, next) =>
        {
            var context = invocation.HttpContext;
            context.Response.Headers.CacheControl = "no-store";
            if (!app.Configuration.GetValue<bool>(Flag)) return Results.NotFound();
            var auth = context.RequestServices.GetRequiredService<AuthService>();
            var user = await auth.GetCurrentUserAsync(context, context.RequestAborted);
            if (user is null) return Results.Json(new { message = "Autenticação necessária." }, statusCode: 401);
            if (!user.IsVerified || string.IsNullOrWhiteSpace(user.CompanyId))
                return Results.Json(new { message = "Confirme sua conta e selecione uma empresa." }, statusCode: 403);
            // Usa as mesmas regras de visibilidade do sistema; ignora qualquer companyId enviado pelo cliente.
            var entities = context.RequestServices.GetRequiredService<EntityService>();
            if (await entities.GetAsync("Company", user.CompanyId, user, context.RequestAborted) is null)
                return Results.Json(new { message = "Empresa indisponível para esta conta." }, statusCode: 403);
            context.Items["shopee.user"] = user;
            try { return await next(invocation); }
            catch (InvalidOperationException)
            { return Results.BadRequest(new { message = "Confira os campos e as configurações da integração." }); }
            catch (Exception ex) when (ex is MongoException or HttpRequestException or TimeoutException)
            {
                // Não logar exceções completas: drivers podem incluir parâmetros/URLs sensíveis.
                app.Logger.LogWarning("Falha isolada na integração Shopee: {ExceptionType}", ex.GetType().Name);
                return Results.Json(new { message = "A integração está temporariamente indisponível. Tente novamente." }, statusCode: 503);
            }
        });

        group.MapGet("/settings", async (HttpContext context, ShopeeRepository repository, ShopeeAuthService auth, CancellationToken ct) =>
        {
            var settings = await repository.SettingsAsync(User(context).CompanyId!, ct);
            var credentials = settings is null ? null : auth.Credentials(settings);
            var status = settings is null ? "not_configured" :
                settings.LastTestAt is not null && (!settings.LastTestSucceeded || credentials?.CanTest != true) ? "error" :
                settings.LastTestSucceeded && settings.LastTestAt > DateTime.UtcNow.AddMinutes(-15) ? "connected" : "configured";
            return Results.Ok(new
            {
                status, partnerId = settings?.PartnerId, shopId = settings?.ShopId,
                environment = settings?.Environment ?? "sandbox", lastSyncAt = settings?.LastSyncAt,
                lastTestAt = settings?.LastTestAt, tokenExpiresAt = credentials?.ExpiresAt,
                hasPartnerKey = credentials is not null, hasAccessToken = !string.IsNullOrEmpty(credentials?.AccessToken),
                hasRefreshToken = !string.IsNullOrEmpty(credentials?.RefreshToken),
                canTest = credentials?.CanTest == true, canPublish = false, canSync = false, canConnect = false
            });
        });
        group.MapPatch("/settings", async (HttpContext context, ShopeeSettingsInput input, ShopeeRepository repository, CancellationToken ct) =>
        {
            if (input.PartnerId <= 0 || input.ShopId <= 0 || input.Environment is not ("sandbox" or "production"))
                return Results.BadRequest(new { message = "Informe Partner ID e Shop ID positivos e selecione o ambiente." });
            var company = User(context).CompanyId!;
            await repository.SaveSettingsAsync(new ShopeeSettings
            { CompanyId = company, PartnerId = input.PartnerId, ShopId = input.ShopId, Environment = input.Environment }, ct);
            await repository.LogAsync(company, "save_settings", "success", "Identificação da loja salva. Credenciais permanecem no servidor.", ct);
            return Results.Ok(new { message = "Configuração salva. Nenhuma chamada à Shopee foi realizada." });
        });
        group.MapPost("/test-connection", async (HttpContext context, ShopeeProvider provider, CancellationToken ct) =>
            Results.Ok(await provider.TestConnectionAsync(User(context).CompanyId!, ct)));
        group.MapPost("/connect", async (HttpContext context, ShopeeProvider provider, CancellationToken ct) =>
            Results.Json(await provider.ConnectAsync(User(context).CompanyId!, ct), statusCode: 501));
        group.MapPost("/sync", () => Results.Json(new { message = "Sincronização indisponível nesta etapa. Nenhum estoque, preço ou pedido foi alterado." }, statusCode: 409));
        group.MapGet("/products", async (HttpContext context, ShopeeProductService products, int? skip, CancellationToken ct) =>
            Results.Ok(await products.ListAsync(User(context), Math.Clamp(skip ?? 0, 0, 1000000), ct)));
        group.MapGet("/products/{productId}", async (HttpContext context, string productId, ShopeeProductService products, CancellationToken ct) =>
        {
            var result = await products.DetailAsync(User(context), productId, ct);
            return result is null ? Results.NotFound(new { message = "Produto não encontrado nesta empresa." }) : Results.Ok(result);
        });
        group.MapPost("/products/{productId}/draft", async (HttpContext context, string productId, ShopeeProductDraft draft, ShopeeProductService products, CancellationToken ct) =>
            await products.SaveAsync(User(context), productId, draft, ct)
                ? Results.Ok(new { message = "Rascunho salvo. Nenhum produto foi publicado." })
                : Results.NotFound(new { message = "Produto não encontrado nesta empresa." }));
        group.MapDelete("/products/{productId}/draft", async (HttpContext context, string productId, ShopeeRepository repository, CancellationToken ct) =>
        {
            var company = User(context).CompanyId!;
            await repository.DeleteDraftAsync(company, productId, ct);
            await repository.LogAsync(company, "delete_draft", "success", "Rascunho experimental removido; cadastro interno preservado.", ct, productId);
            return Results.Ok(new { message = "Rascunho removido." });
        });
        group.MapPost("/products/{productId}/publish", () => Results.Json(new { message = "Publicação externa ainda não implementada. Salve um rascunho para preparar o produto." }, statusCode: 501));
        group.MapGet("/logs", async (HttpContext context, ShopeeRepository repository, int? skip, CancellationToken ct) =>
            Results.Ok(await repository.LogsAsync(User(context).CompanyId!, Math.Clamp(skip ?? 0, 0, 1000000), ct)));
    }

    private static AppUser User(HttpContext context) => (AppUser)context.Items["shopee.user"]!;
}
