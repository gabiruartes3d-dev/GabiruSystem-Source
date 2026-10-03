using System.Net;
using System.Net.Http.Headers;
using System.Net.Mail;
using System.Security.Cryptography;
using System.Diagnostics;
using System.IO.Compression;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using System.Threading.RateLimiting;
using Gabiru.Api.Data;
using Gabiru.Api.Models;
using Gabiru.Api.Services;
using Gabiru.Api.Integrations;
using Gabiru.Api.Integrations.Energy;
using Microsoft.AspNetCore.Http.Features;
using Microsoft.Extensions.FileProviders;
using Microsoft.AspNetCore.StaticFiles;
using Microsoft.AspNetCore.ResponseCompression;
using MongoDB.Driver;
using SixLabors.ImageSharp;
using SixLabors.ImageSharp.Formats.Jpeg;
using SixLabors.ImageSharp.Processing;

var builder = WebApplication.CreateBuilder(args);
builder.Logging.ClearProviders();
builder.Logging.AddSimpleConsole(options => options.TimestampFormat = "yyyy-MM-dd HH:mm:ss ");

var legacyDataDirectory = Path.Combine(builder.Environment.ContentRootPath, "App_Data");
var isAzureAppService = !string.IsNullOrWhiteSpace(
    Environment.GetEnvironmentVariable("WEBSITE_SITE_NAME"));
var dataDirectory = PersistentDataStorage.ResolveDataDirectory(
    builder.Environment.ContentRootPath,
    builder.Configuration["Storage:DataPath"],
    Environment.GetEnvironmentVariable("HOME"),
    isAzureAppService);
var migratedDataFiles = PersistentDataStorage.CopyMissingFiles(
    legacyDataDirectory,
    dataDirectory);
var uploadsDirectory = Path.Combine(dataDirectory, "uploads");
var updatesDirectory = Path.Combine(dataDirectory, "updates");
Directory.CreateDirectory(dataDirectory);
Directory.CreateDirectory(uploadsDirectory);
Directory.CreateDirectory(updatesDirectory);

builder.Services.Configure<FormOptions>(options =>
{
    options.MultipartBodyLengthLimit = 200L * 1024 * 1024;
});
builder.Services.Configure<Microsoft.AspNetCore.Builder.IISServerOptions>(options =>
{
    options.MaxRequestBodySize = 200L * 1024 * 1024;
});
builder.WebHost.ConfigureKestrel(options =>
{
    options.Limits.MaxRequestBodySize = 200L * 1024 * 1024;
});

builder.Services.ConfigureHttpJsonOptions(options =>
{
    options.SerializerOptions.PropertyNamingPolicy = JsonNamingPolicy.CamelCase;
    options.SerializerOptions.PropertyNameCaseInsensitive = true;
});
builder.Services.AddResponseCompression(options =>
{
    options.EnableForHttps = true;
    options.MimeTypes = ResponseCompressionDefaults.MimeTypes
        .Concat(["application/json", "application/problem+json"]);
});
builder.Services.Configure<BrotliCompressionProviderOptions>(options =>
    options.Level = CompressionLevel.Fastest);
builder.Services.Configure<GzipCompressionProviderOptions>(options =>
    options.Level = CompressionLevel.Fastest);
builder.Services.AddSingleton<MongoDbContext>();
builder.Services.AddScoped<AuthService>();
builder.Services.AddScoped<EntityService>();
builder.Services.AddScoped<PlanPolicyService>();
builder.Services.AddScoped<StoreResetService>();
builder.Services.AddSingleton<EmailService>();
builder.Services.AddSingleton<RuntimeMetricsService>();
builder.Services.AddSingleton<OfflineLicenseService>();
builder.Services.AddSingleton<AzureManagementService>();
builder.Services.AddHttpClient();
builder.Services.AddScoped<AneelTariffRepository>();
builder.Services.AddHttpClient<AneelTariffService>(client =>
{
    client.Timeout = TimeSpan.FromSeconds(45);
    client.DefaultRequestHeaders.UserAgent.ParseAdd("GabiruSystem/1.0 (ANEEL public data import)");
});
builder.Services.Configure<FormOptions>(options =>
{
    options.MultipartBodyLengthLimit = 26L * 1024 * 1024;
    options.ValueLengthLimit = 1_024 * 1_024;
});
builder.Services.AddScoped<AsaasService>();
builder.Services.AddScoped<PlanPricingService>();
builder.Services.AddExperimentalIntegrations(builder.Configuration);

var allowedOrigins = builder.Configuration.GetSection("Cors:AllowedOrigins").Get<string[]>()
    ?? ["http://localhost:5173", "http://127.0.0.1:5173"];
builder.Services.AddCors(options => options.AddPolicy("frontend", policy =>
    policy.WithOrigins(allowedOrigins).AllowAnyHeader().AllowAnyMethod()));
builder.Services.AddHsts(options =>
{
    options.MaxAge = TimeSpan.FromDays(365);
    options.IncludeSubDomains = false;
});
builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    options.AddPolicy("auth", context => RateLimitPartition.GetFixedWindowLimiter(
        $"auth:{context.Connection.RemoteIpAddress}",
        _ => new FixedWindowRateLimiterOptions
        {
            PermitLimit = 12,
            Window = TimeSpan.FromMinutes(5),
            QueueLimit = 0,
            AutoReplenishment = true
        }));
    options.AddPolicy("payment", context => RateLimitPartition.GetFixedWindowLimiter(
        $"payment:{context.Connection.RemoteIpAddress}",
        _ => new FixedWindowRateLimiterOptions
        {
            PermitLimit = 4,
            Window = TimeSpan.FromMinutes(10),
            QueueLimit = 0,
            AutoReplenishment = true
        }));
    options.AddPolicy("upload", context => RateLimitPartition.GetFixedWindowLimiter(
        $"upload:{context.Connection.RemoteIpAddress}",
        _ => new FixedWindowRateLimiterOptions
        {
            PermitLimit = 12,
            Window = TimeSpan.FromMinutes(10),
            QueueLimit = 0,
            AutoReplenishment = true
        }));
    options.AddPolicy("energy-import", context => RateLimitPartition.GetFixedWindowLimiter(
        $"energy-import:{context.Connection.RemoteIpAddress}",
        _ => new FixedWindowRateLimiterOptions
        {
            PermitLimit = 1,
            Window = TimeSpan.FromSeconds(30),
            QueueLimit = 0,
            AutoReplenishment = true
        }));
});

var app = builder.Build();
if (migratedDataFiles > 0)
{
    app.Logger.LogInformation(
        "{FileCount} arquivo(s) foram migrados para o armazenamento persistente.",
        migratedDataFiles);
}
app.Logger.LogInformation(
    "Armazenamento de arquivos inicializado em modo {StorageMode}.",
    isAzureAppService || !string.IsNullOrWhiteSpace(builder.Configuration["Storage:DataPath"])
        ? "persistente"
        : "local");

app.Use(async (context, next) =>
{
    context.Response.Headers.TryAdd("X-Content-Type-Options", "nosniff");
    context.Response.Headers.TryAdd("X-Frame-Options", "DENY");
    context.Response.Headers.TryAdd("Referrer-Policy", "no-referrer");
    context.Response.Headers.TryAdd("Permissions-Policy", "camera=(), microphone=(), geolocation=()");
    context.Response.Headers.TryAdd(
        "Content-Security-Policy",
        "default-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'");
    await next();
});

if (!app.Environment.IsDevelopment())
{
    app.UseHsts();
}

app.Use(async (context, next) =>
{
    try
    {
        await next();
    }
    catch (UnauthorizedAccessException exception)
    {
        await WriteErrorAsync(context, StatusCodes.Status403Forbidden, exception.Message);
    }
    catch (PlanRestrictionException exception)
    {
        await WriteErrorAsync(context, StatusCodes.Status403Forbidden, exception.Message);
    }
    catch (InvalidOperationException exception)
    {
        await WriteErrorAsync(context, StatusCodes.Status400BadRequest, exception.Message);
    }
    catch (EntityConflictException exception)
    {
        await WriteJsonErrorAsync(
            context,
            StatusCodes.Status409Conflict,
            exception.Message,
            new JsonObject { ["record"] = exception.CurrentRecord.DeepClone() });
    }
    catch (JsonException exception)
    {
        await WriteErrorAsync(context, StatusCodes.Status400BadRequest, exception.Message);
    }
    catch (MongoWriteException exception) when (exception.WriteError?.Category == ServerErrorCategory.DuplicateKey)
    {
        await WriteErrorAsync(context, StatusCodes.Status409Conflict, "Já existe um registro com esses dados únicos.");
    }
    catch (MongoException exception)
    {
        app.Logger.LogError(exception, "Falha de acesso ao MongoDB em {Method} {Path}", context.Request.Method, context.Request.Path);
        await WriteErrorAsync(context, StatusCodes.Status503ServiceUnavailable, "O banco de dados está temporariamente indisponível.");
    }
    catch (Exception exception)
    {
        app.Logger.LogError(exception, "Erro não tratado na requisição {Method} {Path}", context.Request.Method, context.Request.Path);
        await WriteErrorAsync(context, StatusCodes.Status500InternalServerError, "Ocorreu um erro interno.");
    }
});

app.Use(async (context, next) =>
{
    var metrics = context.RequestServices.GetRequiredService<RuntimeMetricsService>();
    using var request = metrics.BeginRequest();
    try
    {
        await next();
        request.Complete(context.Response.StatusCode);
    }
    catch
    {
        request.Fail();
        throw;
    }
});

app.UseHttpsRedirection();
app.UseResponseCompression();
app.UseCors("frontend");
app.UseRateLimiter();
var uploadContentTypeProvider = new FileExtensionContentTypeProvider();
uploadContentTypeProvider.Mappings[".3mf"] = "model/3mf";
app.UseStaticFiles(new StaticFileOptions
{
    FileProvider = new PhysicalFileProvider(uploadsDirectory),
    RequestPath = "/uploads",
    ContentTypeProvider = uploadContentTypeProvider,
    OnPrepareResponse = context =>
    {
        context.Context.Response.Headers.TryAdd("X-Content-Type-Options", "nosniff");
        var extension = Path.GetExtension(context.File.Name);
        var isImage = new[] { ".jpg", ".jpeg", ".jpe", ".jfif", ".png", ".webp", ".gif", ".bmp" }
            .Contains(extension, StringComparer.OrdinalIgnoreCase);
        context.Context.Response.Headers.CacheControl = isImage
            ? "public,max-age=31536000,immutable"
            : "private,no-store";
        if (!isImage)
            context.Context.Response.Headers.Append("Content-Disposition", "attachment");
    }
});
var apkContentTypeProvider = new FileExtensionContentTypeProvider();
apkContentTypeProvider.Mappings[".apk"] = "application/vnd.android.package-archive";
app.UseStaticFiles(new StaticFileOptions
{
    FileProvider = new PhysicalFileProvider(updatesDirectory),
    RequestPath = "/downloads",
    ContentTypeProvider = apkContentTypeProvider
});

await using (var scope = app.Services.CreateAsyncScope())
{
    var db = scope.ServiceProvider.GetRequiredService<MongoDbContext>();
    await db.InitializeAsync();
    await scope.ServiceProvider.GetRequiredService<AneelTariffRepository>().EnsureIndexesAsync(CancellationToken.None);
}

app.MapGet("/api/health", () => Results.Ok(new { status = "ok", service = "Gabiru.Api" }));
app.MapExperimentalIntegrations();

var energyTariffs = app.MapGroup("/api/energy/tariffs");
energyTariffs.MapGet("/current", async (string cnpj, HttpContext context, AuthService auth, AneelTariffRepository repository, CancellationToken ct) =>
{
    if (await auth.GetCurrentUserAsync(context, ct) is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    var digits = new string(cnpj.Where(char.IsDigit).ToArray());
    if (digits.Length != 14) return Error(StatusCodes.Status400BadRequest, "CNPJ da distribuidora inválido.");
    return Results.Json(await repository.CurrentAsync(digits, ct));
});
energyTariffs.MapGet("/history", async (string cnpj, HttpContext context, AuthService auth, AneelTariffRepository repository, CancellationToken ct) =>
{
    if (await auth.GetCurrentUserAsync(context, ct) is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    var digits = new string(cnpj.Where(char.IsDigit).ToArray());
    if (digits.Length != 14) return Error(StatusCodes.Status400BadRequest, "CNPJ da distribuidora inválido.");
    return Results.Json(await repository.HistoryAsync(digits, ct));
});
energyTariffs.MapPost("/update", async (AneelTariffImportRequest request, HttpContext context, AuthService auth, AneelTariffService service, CancellationToken ct) =>
{
    var user = await auth.GetCurrentUserAsync(context, ct);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    if (!user.DonoDoSaas && !string.Equals(user.Role, "admin", StringComparison.OrdinalIgnoreCase))
        return Error(StatusCodes.Status403Forbidden, "Somente administradores podem atualizar a base oficial de tarifas.");
    try
    {
        var result = await service.ImportAsync(request.Cnpj, user.Id, ct);
        return Results.Ok(new { imported = result.Imported, skipped_recent = result.SkippedRecent, source = AneelTariffService.DatasetUrl, updated_at = DateTime.UtcNow });
    }
    catch (ArgumentException e) { return Error(StatusCodes.Status400BadRequest, e.Message); }
    catch (Exception) { return Error(StatusCodes.Status502BadGateway, "Não foi possível atualizar os dados da ANEEL. Consulte o log administrativo para detalhes."); }
}).RequireRateLimiting("energy-import");
energyTariffs.MapGet("/logs", async (HttpContext context, AuthService auth, AneelTariffRepository repository, CancellationToken ct) =>
{
    var user = await auth.GetCurrentUserAsync(context, ct);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    if (!user.DonoDoSaas && !string.Equals(user.Role, "admin", StringComparison.OrdinalIgnoreCase))
        return Error(StatusCodes.Status403Forbidden, "Acesso restrito a administradores.");
    return Results.Json(await repository.LogsAsync(ct));
});

app.MapGet("/api/saas/plans", async (
    HttpContext context,
    AuthService authService,
    PlanPricingService pricing,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    var prices = await pricing.GetAllAsync(cancellationToken);
    return Results.Ok(PlanCatalog.All.Values.Select(plan =>
    {
        var price = prices[plan.Tier];
        return new
        {
            tier = plan.Tier,
            listPrice = price.ListPrice,
            discount = price.Discount,
            finalPrice = price.FinalPrice,
            discountLabel = price.DiscountLabel,
            available = price.Available
        };
    }));
});

var asaasPayments = app.MapGroup("/api/payments/asaas");
asaasPayments.MapGet("/status", async (
    HttpContext context,
    AuthService authService,
    MongoDbContext db,
    AsaasService asaas,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    SaasPayment? latest = null;
    if (!string.IsNullOrWhiteSpace(user.CompanyId))
    {
        // A assinatura recorrente é a fonte de verdade para o cartão de plano.
        // Cobranças avulsas criadas depois não podem esconder um cancelamento.
        latest = await db.SaasPayments.Find(x =>
                x.CompanyId == user.CompanyId && x.ProviderSubscriptionId != null)
            .SortByDescending(x => x.UpdatedDate)
            .FirstOrDefaultAsync(cancellationToken);
        latest ??= await db.SaasPayments.Find(x => x.CompanyId == user.CompanyId)
            .SortByDescending(x => x.UpdatedDate)
            .FirstOrDefaultAsync(cancellationToken);
    }
    return Results.Ok(new
    {
        configured = asaas.IsConfigured,
        provider = "Asaas",
        payment = latest is null ? null : PublicAsaasPayment(latest)
    });
});

asaasPayments.MapPost("/cancel", async (
    HttpContext context,
    AuthService authService,
    MongoDbContext db,
    AsaasService asaas,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    if (string.IsNullOrWhiteSpace(user.CompanyId))
        return Error(StatusCodes.Status400BadRequest, "Sua conta não está vinculada a uma empresa.");

    var payment = await db.SaasPayments.Find(x =>
            x.CompanyId == user.CompanyId && x.ProviderSubscriptionId != null)
        .SortByDescending(x => x.CreatedDate)
        .FirstOrDefaultAsync(cancellationToken);
    if (payment is null) return Error(StatusCodes.Status404NotFound, "Nenhuma assinatura recorrente foi encontrada.");
    if (payment.Status == "CANCELLED")
        return Results.Ok(new { payment = PublicAsaasPayment(payment), alreadyCancelled = true });

    await asaas.CancelSubscriptionAsync(payment.ProviderSubscriptionId!, cancellationToken);
    var cancelledAt = DateTime.UtcNow;
    payment.Status = "CANCELLED";
    payment.PendingKey = null;
    payment.CancelledAt = cancelledAt;
    payment.UpdatedDate = cancelledAt;
    await db.SaasPayments.UpdateManyAsync(
        x => x.CompanyId == user.CompanyId && x.ProviderSubscriptionId == payment.ProviderSubscriptionId,
        Builders<SaasPayment>.Update
            .Set(x => x.Status, "CANCELLED")
            .Set(x => x.PendingKey, null)
            .Set(x => x.CancelledAt, cancelledAt)
            .Set(x => x.UpdatedDate, cancelledAt),
        cancellationToken: cancellationToken);
    return Results.Ok(new { payment = PublicAsaasPayment(payment), alreadyCancelled = false });
}).RequireRateLimiting("payment");

asaasPayments.MapPost("/pix", async (
    HttpContext context,
    CreateAsaasPixRequest request,
    AuthService authService,
    MongoDbContext db,
    AsaasService asaas,
    PlanPricingService planPricing,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    if (user.DonoDoSaas) return Error(StatusCodes.Status400BadRequest, "A conta administradora não precisa contratar um plano.");
    if (string.IsNullOrWhiteSpace(user.CompanyId)) return Error(StatusCodes.Status400BadRequest, "Sua conta ainda não está vinculada a uma empresa.");

    var plan = PlanCatalog.Get(request.PlanTier);
    if (plan.Tier == "free") return Error(StatusCodes.Status400BadRequest, "Selecione um plano pago.");
    var cpfCnpj = Regex.Replace(request.CpfCnpj ?? string.Empty, @"\D", string.Empty);
    if (!IsValidCpfCnpj(cpfCnpj))
        return Error(StatusCodes.Status400BadRequest, "Informe um CPF ou CNPJ válido para gerar a cobrança PIX.");
    var price = await planPricing.GetAsync(plan.Tier, cancellationToken);
    if (!price.Available) return Error(StatusCodes.Status400BadRequest, "Este plano não está disponível para contratação no momento.");

    var latestSubscription = await db.SaasPayments.Find(x =>
            x.CompanyId == user.CompanyId &&
            x.ProviderSubscriptionId != null)
        .SortByDescending(x => x.CreatedDate)
        .FirstOrDefaultAsync(cancellationToken);
    if (latestSubscription?.ProviderSubscriptionId is { Length: > 0 } latestSubscriptionId)
    {
        var providerSubscription = await asaas.GetSubscriptionAsync(latestSubscriptionId, cancellationToken);
        if (providerSubscription.Status == "ACTIVE")
            return Error(StatusCodes.Status409Conflict,
                "Já existe uma assinatura mensal ativa para esta empresa. Cancele ou altere a assinatura atual antes de contratar outro plano.");
    }

    var existingPending = await db.SaasPayments.Find(x =>
            x.CompanyId == user.CompanyId &&
            x.Status == "PENDING" &&
            x.ProviderPaymentId != null &&
            x.CreatedDate >= DateTime.UtcNow.AddDays(-8))
        .SortByDescending(x => x.CreatedDate)
        .FirstOrDefaultAsync(cancellationToken);
    if (existingPending?.ProviderPaymentId is { Length: > 0 } existingPaymentId)
    {
        var existingCharge = await asaas.GetPixChargeAsync(existingPaymentId, cancellationToken);
        existingPending.DueDate = DateTime.TryParse(existingCharge.DueDate, out var existingDueDate)
            ? existingDueDate.Date
            : existingPending.DueDate;
        existingPending.UpdatedDate = DateTime.UtcNow;
        await db.SaasPayments.ReplaceOneAsync(x => x.Id == existingPending.Id, existingPending, cancellationToken: cancellationToken);
        return Results.Ok(new
        {
            payment = PublicAsaasPayment(existingPending),
            pix = new
            {
                copyPaste = existingCharge.Payload,
                encodedImage = existingCharge.EncodedImage,
                invoiceUrl = existingCharge.InvoiceUrl,
                dueDate = existingCharge.DueDate,
                expiresAt = existingCharge.ExpiresAt,
                reused = true
            }
        });
    }
    if (existingPending?.ProviderSubscriptionId is { Length: > 0 } existingSubscriptionId)
    {
        var existingCharge = await asaas.GetPendingSubscriptionChargeAsync(existingSubscriptionId, cancellationToken);
        existingPending.ProviderPaymentId = existingCharge.PaymentId;
        existingPending.DueDate = DateTime.TryParse(existingCharge.DueDate, out var existingDueDate)
            ? existingDueDate.Date
            : existingPending.DueDate;
        existingPending.UpdatedDate = DateTime.UtcNow;
        await db.SaasPayments.ReplaceOneAsync(x => x.Id == existingPending.Id, existingPending, cancellationToken: cancellationToken);
        return Results.Ok(new
        {
            payment = PublicAsaasPayment(existingPending),
            pix = new
            {
                copyPaste = existingCharge.Payload,
                encodedImage = existingCharge.EncodedImage,
                invoiceUrl = existingCharge.InvoiceUrl,
                dueDate = existingCharge.DueDate,
                expiresAt = existingCharge.ExpiresAt,
                reused = true
            }
        });
    }

    var payment = new SaasPayment
    {
        CompanyId = user.CompanyId,
        UserId = user.Id,
        PlanTier = plan.Tier,
        Amount = price.FinalPrice,
        PendingKey = user.CompanyId
    };
    try
    {
        await db.SaasPayments.InsertOneAsync(payment, cancellationToken: cancellationToken);
    }
    catch (MongoWriteException exception) when (exception.WriteError?.Category == ServerErrorCategory.DuplicateKey)
    {
        var concurrentPayment = await db.SaasPayments.Find(x => x.PendingKey == user.CompanyId)
            .FirstOrDefaultAsync(cancellationToken);
        if (concurrentPayment?.ProviderPaymentId is not { Length: > 0 } concurrentPaymentId)
        {
            if (concurrentPayment?.ProviderSubscriptionId is { Length: > 0 } concurrentSubscriptionId)
            {
                var subscriptionCharge = await asaas.GetPendingSubscriptionChargeAsync(concurrentSubscriptionId, cancellationToken);
                concurrentPayment.ProviderPaymentId = subscriptionCharge.PaymentId;
                concurrentPayment.DueDate = DateTime.TryParse(subscriptionCharge.DueDate, out var subscriptionDueDate)
                    ? subscriptionDueDate.Date
                    : concurrentPayment.DueDate;
                concurrentPayment.UpdatedDate = DateTime.UtcNow;
                await db.SaasPayments.ReplaceOneAsync(x => x.Id == concurrentPayment.Id, concurrentPayment, cancellationToken: cancellationToken);
                return Results.Ok(new
                {
                    payment = PublicAsaasPayment(concurrentPayment),
                    pix = new
                    {
                        copyPaste = subscriptionCharge.Payload,
                        encodedImage = subscriptionCharge.EncodedImage,
                        invoiceUrl = subscriptionCharge.InvoiceUrl,
                        dueDate = subscriptionCharge.DueDate,
                        expiresAt = subscriptionCharge.ExpiresAt,
                        reused = true
                    }
                });
            }
            throw new InvalidOperationException("A assinatura está sendo criada. Aguarde alguns segundos e tente novamente.");
        }

        var concurrentCharge = await asaas.GetPixChargeAsync(concurrentPaymentId, cancellationToken);
        return Results.Ok(new
        {
            payment = PublicAsaasPayment(concurrentPayment),
            pix = new
            {
                copyPaste = concurrentCharge.Payload,
                encodedImage = concurrentCharge.EncodedImage,
                invoiceUrl = concurrentCharge.InvoiceUrl,
                dueDate = concurrentCharge.DueDate,
                expiresAt = concurrentCharge.ExpiresAt,
                reused = true
            }
        });
    }
    try
    {
        var subscription = await asaas.CreatePixSubscriptionAsync(user, payment, cpfCnpj, cancellationToken);
        payment.ProviderCustomerId = subscription.CustomerId;
        payment.ProviderSubscriptionId = subscription.SubscriptionId;
        payment.UpdatedDate = DateTime.UtcNow;
        await db.SaasPayments.ReplaceOneAsync(x => x.Id == payment.Id, payment, cancellationToken: cancellationToken);

        var charge = await asaas.GetPendingSubscriptionChargeAsync(subscription.SubscriptionId, cancellationToken);
        payment.ProviderPaymentId = charge.PaymentId;
        payment.DueDate = DateTime.TryParse(charge.DueDate, out var dueDate) ? dueDate.Date : null;
        payment.UpdatedDate = DateTime.UtcNow;
        await db.SaasPayments.ReplaceOneAsync(x => x.Id == payment.Id, payment, cancellationToken: cancellationToken);
        return Results.Ok(new
        {
            payment = PublicAsaasPayment(payment),
            pix = new
            {
                copyPaste = charge.Payload,
                encodedImage = charge.EncodedImage,
                invoiceUrl = charge.InvoiceUrl,
                dueDate = charge.DueDate,
                expiresAt = charge.ExpiresAt
            }
        });
    }
    catch
    {
        if (string.IsNullOrWhiteSpace(payment.ProviderSubscriptionId))
            await db.SaasPayments.DeleteOneAsync(x => x.Id == payment.Id, cancellationToken);
        throw;
    }
}).RequireRateLimiting("payment");

asaasPayments.MapPost("/webhook", async (
    HttpContext context,
    MongoDbContext db,
    CancellationToken cancellationToken) =>
{
    var expectedToken = builder.Configuration["Asaas:WebhookToken"]?.Trim();
    var receivedToken = context.Request.Headers["asaas-access-token"].ToString();
    if (string.IsNullOrWhiteSpace(expectedToken) ||
        !CryptographicOperations.FixedTimeEquals(
            System.Text.Encoding.UTF8.GetBytes(expectedToken),
            System.Text.Encoding.UTF8.GetBytes(receivedToken)))
        return Error(StatusCodes.Status401Unauthorized, "Webhook não autorizado.");

    var body = await JsonNode.ParseAsync(context.Request.Body, cancellationToken: cancellationToken) as JsonObject;
    if (body is null) return Error(StatusCodes.Status400BadRequest, "Webhook inválido.");
    var eventId = body["id"]?.ToString();
    var eventName = body["event"]?.ToString();
    var providerPaymentId = body["payment"]?["id"]?.ToString();
    var providerSubscriptionId = body["payment"]?["subscription"]?.ToString();
    if (string.IsNullOrWhiteSpace(eventId) || string.IsNullOrWhiteSpace(providerPaymentId))
        return Results.Ok(new { ignored = true });

    var payment = await db.SaasPayments.Find(x => x.ProviderPaymentId == providerPaymentId)
        .FirstOrDefaultAsync(cancellationToken);
    if (payment is null && !string.IsNullOrWhiteSpace(providerSubscriptionId) &&
        eventName is "PAYMENT_RECEIVED" or "PAYMENT_CONFIRMED")
    {
        var subscription = await db.SaasPayments.Find(x => x.ProviderSubscriptionId == providerSubscriptionId)
            .SortByDescending(x => x.CreatedDate)
            .FirstOrDefaultAsync(cancellationToken);
        if (subscription is not null)
        {
            // A primeira cobrança reutiliza o registro da assinatura. Nas
            // renovações, preservamos cada mês como um lançamento próprio.
            if (string.IsNullOrWhiteSpace(subscription.ProviderPaymentId))
            {
                subscription.ProviderPaymentId = providerPaymentId;
                payment = subscription;
            }
            else
            {
                payment = new SaasPayment
                {
                    CompanyId = subscription.CompanyId,
                    UserId = subscription.UserId,
                    PlanTier = subscription.PlanTier,
                    Amount = subscription.Amount,
                    ProviderCustomerId = subscription.ProviderCustomerId,
                    ProviderSubscriptionId = subscription.ProviderSubscriptionId,
                    ProviderPaymentId = providerPaymentId
                };
                try
                {
                    await db.SaasPayments.InsertOneAsync(payment, cancellationToken: cancellationToken);
                }
                catch (MongoWriteException exception) when (exception.WriteError?.Category == ServerErrorCategory.DuplicateKey)
                {
                    payment = await db.SaasPayments.Find(x => x.ProviderPaymentId == providerPaymentId)
                        .FirstOrDefaultAsync(cancellationToken);
                }
            }
        }
    }
    if (payment is null || payment.ProcessedWebhookEventId == eventId)
        return Results.Ok(new { received = true });

    if (eventName is "PAYMENT_RECEIVED" or "PAYMENT_CONFIRMED")
    {
        if (string.IsNullOrWhiteSpace(payment.ProviderPaymentId))
            return Error(StatusCodes.Status400BadRequest, "Cobrança sem identificador do provedor.");
        var providerPayment = await context.RequestServices
            .GetRequiredService<AsaasService>()
            .GetPaymentAsync(payment.ProviderPaymentId, cancellationToken);
        if (providerPayment.Id != payment.ProviderPaymentId ||
            providerPayment.BillingType != "PIX" ||
            (!string.IsNullOrWhiteSpace(payment.ProviderSubscriptionId) &&
             providerPayment.SubscriptionId != payment.ProviderSubscriptionId) ||
            providerPayment.Status is not ("RECEIVED" or "CONFIRMED") ||
            Math.Abs(providerPayment.Value - payment.Amount) > 0.01m)
        {
            app.Logger.LogWarning(
                "Webhook Asaas rejeitado para pagamento {PaymentId}: status {Status}, tipo {BillingType}, valor {Value}.",
                payment.Id,
                providerPayment.Status,
                providerPayment.BillingType,
                providerPayment.Value);
            return Error(StatusCodes.Status400BadRequest, "A cobrança não foi confirmada pelo Asaas.");
        }
        var company = await db.EntityRecords.Find(x => x.EntityName == "Company" && x.Id == payment.CompanyId && x.DeletedAt == null)
            .FirstOrDefaultAsync(cancellationToken);
        if (company is not null)
        {
            var data = JsonNode.Parse(company.DataJson) as JsonObject ?? new JsonObject();
            data["plan_tier"] = payment.PlanTier;
            data["plan_payment_provider"] = "asaas";
            data["plan_paid_at"] = DateTime.UtcNow.ToString("O");
            data["plan_expires_at"] = DateTime.UtcNow.AddMonths(1).ToString("O");
            company.DataJson = data.ToJsonString();
            company.UpdatedDate = DateTime.UtcNow;
            await db.EntityRecords.ReplaceOneAsync(x => x.Id == company.Id, company, cancellationToken: cancellationToken);
        }
        payment.Status = "CONFIRMED";
        payment.PendingKey = null;
        payment.PaidAt = DateTime.UtcNow;
        payment.PlanExpiresAt = DateTime.UtcNow.AddMonths(1);
        payment.DueDate = providerPayment.DueDate;
    }
    else if (eventName is "PAYMENT_OVERDUE" or "PAYMENT_DELETED" or "PAYMENT_REFUNDED")
    {
        payment.Status = eventName.Replace("PAYMENT_", string.Empty);
        payment.PendingKey = null;
    }
    payment.ProcessedWebhookEventId = eventId;
    payment.UpdatedDate = DateTime.UtcNow;
    await db.SaasPayments.ReplaceOneAsync(x => x.Id == payment.Id, payment, cancellationToken: cancellationToken);
    return Results.Ok(new { received = true });
});

app.MapGet("/api/app/version", async (
    HttpContext context,
    MongoDbContext db,
    CancellationToken cancellationToken) =>
{
    var records = await db.EntityRecords
        .Find(x => x.EntityName == "AppVersion" && x.DeletedAt == null)
        .ToListAsync(cancellationToken);
    var current = records
        .Where(record => AppVersionData(record)["active"]?.GetValue<bool?>() == true)
        .OrderByDescending(record => AppVersionCode(record))
        .FirstOrDefault();
    return current is null ? Results.NoContent() : Results.Json(PublicAppVersion(current, context));
});

app.MapGet("/api/app/versions", async (
    HttpContext context,
    AuthService authService,
    MongoDbContext db,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    if (!user.DonoDoSaas) return Error(StatusCodes.Status403Forbidden, "Apenas o dono do SaaS pode gerenciar versões.");
    var records = await db.EntityRecords
        .Find(x => x.EntityName == "AppVersion" && x.DeletedAt == null)
        .ToListAsync(cancellationToken);
    return Results.Json(records
        .OrderByDescending(AppVersionCode)
        .Select(record => PublicAppVersion(record, context)));
});

app.MapPost("/api/app/versions/publish", async (
    HttpContext context,
    AuthService authService,
    EntityService entityService,
    MongoDbContext db,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    if (!user.DonoDoSaas) return Error(StatusCodes.Status403Forbidden, "Apenas o dono do SaaS pode publicar versões.");
    if (!context.Request.HasFormContentType)
        return Error(StatusCodes.Status400BadRequest, "Envie o APK e os dados da versão como formulário.");

    var form = await context.Request.ReadFormAsync(cancellationToken);
    var apk = form.Files.GetFile("apk");
    var versionName = form["versionName"].ToString().Trim();
    if (apk is null || apk.Length == 0) return Error(StatusCodes.Status400BadRequest, "Arquivo APK ausente.");
    if (apk.Length > 200L * 1024 * 1024) return Error(StatusCodes.Status413PayloadTooLarge, "O APK excede 200 MB.");
    if (!Regex.IsMatch(versionName, @"^\d+\.\d+\.\d+(?:[-+][a-zA-Z0-9.-]+)?$"))
        return Error(StatusCodes.Status400BadRequest, "Informe a versão no formato 1.2.3.");
    if (!int.TryParse(form["versionCode"], out var versionCode) || versionCode <= 0)
        return Error(StatusCodes.Status400BadRequest, "versionCode deve ser um número inteiro positivo.");
    var minimumVersionCode = int.TryParse(form["minimumVersionCode"], out var minimum) ? minimum : 0;
    var mandatory = bool.TryParse(form["mandatory"], out var mandatoryValue) && mandatoryValue;
    var level = form["level"].ToString().Trim().ToLowerInvariant();
    if (level is not ("optional" or "recommended" or "mandatory"))
        level = mandatory ? "mandatory" : "optional";

    var safeVersion = Regex.Replace(versionName, "[^a-zA-Z0-9._-]", "_");
    var storedName = $"GabiruSystem-v{safeVersion}.apk";
    var targetPath = Path.Combine(updatesDirectory, storedName);
    var temporaryPath = $"{targetPath}.{Guid.NewGuid():N}.tmp";
    byte[] hash;
    await using (var source = apk.OpenReadStream())
    await using (var target = File.Create(temporaryPath))
    {
        using var sha = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        var buffer = new byte[81920];
        int read;
        while ((read = await source.ReadAsync(buffer, cancellationToken)) > 0)
        {
            await target.WriteAsync(buffer.AsMemory(0, read), cancellationToken);
            sha.AppendData(buffer, 0, read);
        }
        hash = sha.GetHashAndReset();
    }
    File.Move(temporaryPath, targetPath, overwrite: true);

    var existing = await db.EntityRecords
        .Find(x => x.EntityName == "AppVersion" && x.DeletedAt == null)
        .ToListAsync(cancellationToken);
    foreach (var record in existing.Where(record => AppVersionData(record)["active"]?.GetValue<bool?>() == true))
    {
        var data = AppVersionData(record);
        data["active"] = false;
        record.DataJson = data.ToJsonString();
        record.UpdatedDate = DateTime.UtcNow;
        record.Version++;
        await db.EntityRecords.ReplaceOneAsync(x => x.Id == record.Id, record, cancellationToken: cancellationToken);
    }

    JsonArray notes;
    var releaseNotes = form["releaseNotes"].ToString();
    try
    {
        notes = JsonNode.Parse(releaseNotes) as JsonArray ?? [];
    }
    catch (JsonException)
    {
        notes = new JsonArray(releaseNotes
            .Split(['\r', '\n'], StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Select(line => JsonValue.Create(line))
            .ToArray());
    }
    var created = await entityService.CreateAsync("AppVersion", new JsonObject
    {
        ["version_name"] = versionName,
        ["version_code"] = versionCode,
        ["minimum_version_code"] = Math.Max(0, minimumVersionCode),
        ["mandatory"] = mandatory || level == "mandatory",
        ["level"] = level,
        ["apk_url"] = $"/downloads/{storedName}",
        ["file_size"] = apk.Length,
        ["sha256"] = Convert.ToHexString(hash).ToLowerInvariant(),
        ["release_notes"] = notes,
        ["published_at"] = DateTime.UtcNow.ToString("O"),
        ["active"] = true
    }, user, cancellationToken);
    var createdRecord = await db.EntityRecords
        .Find(x => x.EntityName == "AppVersion" && x.Id == created["id"]!.ToString())
        .FirstAsync(cancellationToken);
    return Results.Json(PublicAppVersion(createdRecord, context), statusCode: StatusCodes.Status201Created);
}).DisableAntiforgery();

app.MapGet("/api/system/usage", async (
    HttpContext context,
    AuthService authService,
    RuntimeMetricsService metrics,
    AzureManagementService azureManagement,
    IHostEnvironment environment,
    IConfiguration configuration,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    if (!user.DonoDoSaas) return Error(StatusCodes.Status403Forbidden, "Apenas o dono do SaaS pode consultar o consumo dos serviços.");

    var process = Process.GetCurrentProcess();
    var sku = Environment.GetEnvironmentVariable("WEBSITE_SKU") ?? "Local";
    var storageRoot = Environment.GetEnvironmentVariable("HOME") ?? environment.ContentRootPath;
    var storage = MeasureDirectory(storageRoot);
    var uploads = MeasureDirectory(uploadsDirectory);
    var storageLimitBytes = ResolveStorageLimitBytes(sku, configuration);
    var memoryLimitBytes = ResolveMemoryLimitBytes(sku);
    var instanceId = Environment.GetEnvironmentVariable("WEBSITE_INSTANCE_ID");

    var officialAzure = await azureManagement.GetUsageAsync(cancellationToken);
    return Results.Ok(new
    {
        captured_at = DateTimeOffset.UtcNow,
        azure = new
        {
            is_azure = !string.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable("WEBSITE_SITE_NAME")),
            site_name = Environment.GetEnvironmentVariable("WEBSITE_SITE_NAME") ?? "Ambiente local",
            plan = sku,
            region = Environment.GetEnvironmentVariable("REGION_NAME") ?? "Local",
            operating_system = OperatingSystem.IsWindows() ? "Windows" : "Linux",
            instance_id = string.IsNullOrWhiteSpace(instanceId) ? null : instanceId[..Math.Min(8, instanceId.Length)]
        },
        storage = new
        {
            used_bytes = storage.Bytes,
            limit_bytes = storageLimitBytes,
            usage_percent = Percentage(storage.Bytes, storageLimitBytes),
            file_count = storage.Files,
            uploads_bytes = uploads.Bytes,
            uploads_file_count = uploads.Files
        },
        runtime = new
        {
            memory_bytes = process.WorkingSet64,
            memory_limit_bytes = memoryLimitBytes,
            memory_usage_percent = Percentage(process.WorkingSet64, memoryLimitBytes),
            cpu_seconds = process.TotalProcessorTime.TotalSeconds,
            uptime_seconds = Math.Max(0, (DateTimeOffset.UtcNow - metrics.StartedAt).TotalSeconds),
            processor_count = Environment.ProcessorCount,
            request_count = metrics.RequestCount,
            active_requests = metrics.ActiveRequestCount,
            server_error_count = metrics.ServerErrorCount,
            average_request_ms = Math.Round(metrics.AverageRequestMilliseconds, 1)
        },
        official = officialAzure
    });
});

app.MapPost("/api/store/format", async (
    StoreFormatRequest request,
    HttpContext context,
    AuthService authService,
    StoreResetService storeResetService,
    MongoDbContext db,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    if (!string.Equals(request.Confirmation, "FORMATAR", StringComparison.Ordinal))
        return Error(StatusCodes.Status422UnprocessableEntity, "Digite FORMATAR para confirmar a exclusão definitiva.");
    if (string.IsNullOrWhiteSpace(request.CompanyId) ||
        !string.Equals(request.CompanyId, user.CompanyId, StringComparison.Ordinal))
    {
        return Error(StatusCodes.Status403Forbidden, "A loja informada não pertence ao usuário autenticado.");
    }

    var result = await storeResetService.FormatAsync(
        request.CompanyId,
        user,
        context.Request.Host.Host,
        uploadsDirectory,
        cancellationToken);
    if (result is null)
        return Error(StatusCodes.Status404NotFound, "Loja não encontrada.");

    var refreshedUser = await db.Users
        .Find(x => x.Id == user.Id)
        .FirstAsync(cancellationToken);
    app.Logger.LogWarning(
        "A loja {CompanyId} foi formatada pelo usuário {UserId}: {DeletedRecords} registros e {DeletedFiles} arquivos removidos.",
        result.CompanyId,
        user.Id,
        result.DeletedRecords,
        result.DeletedFiles);
    return Results.Ok(new
    {
        success = true,
        result.CompanyId,
        result.DeletedRecords,
        result.DetachedUsers,
        result.DeletedFiles,
        result.SharedFiles,
        result.FailedFiles,
        result.DeletedRemoteFolders,
        result.FailedRemoteFolders,
        user = AuthService.ToResponse(refreshedUser)
    });
});

app.MapDelete("/api/saas/companies/{companyId}", async (
    string companyId,
    HttpContext context,
    AuthService authService,
    StoreResetService storeResetService,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    var result = await storeResetService.DeleteCompanyAsync(
        companyId,
        user,
        context.Request.Host.Host,
        uploadsDirectory,
        cancellationToken);
    if (result is null)
        return Error(StatusCodes.Status404NotFound, "Empresa não encontrada.");

    app.Logger.LogWarning(
        "A empresa {CompanyId} foi excluída definitivamente pelo dono do SaaS {UserId}: {DeletedRecords} registros, {DeletedUsers} usuários e {DeletedFiles} arquivos removidos.",
        result.CompanyId,
        user.Id,
        result.DeletedRecords,
        result.DeletedUsers,
        result.DeletedFiles);
    return Results.Ok(result);
});

var auth = app.MapGroup("/api/auth").RequireRateLimiting("auth");

auth.MapPost("/register", async (
    RegisterRequest request,
    HttpContext context,
    MongoDbContext db,
    StoreResetService storeResetService,
    EmailService emailService,
    IHostEnvironment environment,
    CancellationToken cancellationToken) =>
{
    var email = NormalizeEmail(request.Email);
    if (!IsValidEmail(email)) return Error(StatusCodes.Status400BadRequest, "Informe um e-mail válido.");
    if (request.Password?.Length < 8) return Error(StatusCodes.Status422UnprocessableEntity, "A senha deve ter pelo menos 8 caracteres.");

    var existing = await db.Users.Find(x => x.Email == email).FirstOrDefaultAsync(cancellationToken);
    if (existing is not null)
    {
        var legacyCompanyRemoved = await storeResetService
            .TryCleanupLegacyDeletedCompanyForEmailAsync(
                email,
                context.Request.Host.Host,
                uploadsDirectory,
                cancellationToken);
        if (legacyCompanyRemoved)
            existing = await db.Users.Find(x => x.Email == email).FirstOrDefaultAsync(cancellationToken);
    }
    if (existing is not null)
        return Error(StatusCodes.Status409Conflict, existing.IsVerified ? "Este e-mail já está cadastrado." : "Este e-mail aguarda verificação.");

    var (passwordHash, passwordSalt) = AuthService.HashPassword(request.Password!);
    var user = new AppUser
    {
        Email = email,
        PasswordHash = passwordHash,
        PasswordSalt = passwordSalt,
        // O privilégio de dono é concedido somente por administração direta
        // no banco. Nunca por ordem de cadastro, que permitiria corrida na
        // primeira criação de conta.
        Role = "user",
        DonoDoSaas = false
    };
    var code = RandomNumberGenerator.GetInt32(0, 1_000_000).ToString("D6");
    await db.Users.InsertOneAsync(user, cancellationToken: cancellationToken);
    await db.VerificationCodes.UpdateManyAsync(
        x => x.UserId == user.Id && x.UsedAt == null,
        Builders<VerificationCode>.Update.Set(x => x.UsedAt, DateTime.UtcNow),
        cancellationToken: cancellationToken);
    await db.VerificationCodes.InsertOneAsync(new VerificationCode
    {
        UserId = user.Id,
        CodeHash = AuthService.HashToken(code),
        ExpiresAt = DateTime.UtcNow.AddMinutes(15)
    }, cancellationToken: cancellationToken);

    var delivered = await emailService.SendVerificationCodeAsync(email, code, cancellationToken);
    if (!delivered && !environment.IsDevelopment())
        return Error(StatusCodes.Status503ServiceUnavailable, "O serviço de e-mail não está configurado.");

    var response = new JsonObject { ["verification_required"] = true };
    if (!delivered && environment.IsDevelopment()) response["dev_otp"] = code;
    return Results.Json(response, statusCode: StatusCodes.Status201Created);
});

auth.MapPost("/verify-otp", async (
    VerifyOtpRequest request,
    MongoDbContext db,
    AuthService authService,
    CancellationToken cancellationToken) =>
{
    var email = NormalizeEmail(request.Email);
    var user = await db.Users.Find(x => x.Email == email).FirstOrDefaultAsync(cancellationToken);
    if (user is null) return Error(StatusCodes.Status400BadRequest, "Código inválido ou expirado.");

    var otpCode = NormalizeOtpCode(request.OtpCode);
    if (otpCode.Length != 6)
        return Error(StatusCodes.Status400BadRequest, "Código inválido ou expirado.");

    var now = DateTime.UtcNow;
    var codeHash = AuthService.HashToken(otpCode);
    var verification = await db.VerificationCodes.FindOneAndUpdateAsync(
        x => x.UserId == user.Id &&
             x.CodeHash == codeHash &&
             x.UsedAt == null &&
             x.ExpiresAt > now,
        Builders<VerificationCode>.Update.Set(x => x.UsedAt, now),
        new FindOneAndUpdateOptions<VerificationCode>
        {
            ReturnDocument = ReturnDocument.After
        },
        cancellationToken);
    if (verification is null)
        return Error(StatusCodes.Status400BadRequest, "Código inválido ou expirado.");

    user.IsVerified = true;
    user.UpdatedDate = now;
    await db.Users.ReplaceOneAsync(x => x.Id == user.Id, user, cancellationToken: cancellationToken);
    await db.VerificationCodes.UpdateManyAsync(
        x => x.UserId == user.Id && x.UsedAt == null,
        Builders<VerificationCode>.Update.Set(x => x.UsedAt, now),
        cancellationToken: cancellationToken);
    var session = await authService.CreateSessionAsync(user, cancellationToken);
    return Results.Json(new JsonObject
    {
        ["access_token"] = session.Token,
        ["expires_at"] = session.ExpiresAt.ToString("O"),
        ["user"] = AuthService.ToResponse(user)
    });
});

auth.MapPost("/resend-otp", async (
    EmailRequest request,
    MongoDbContext db,
    EmailService emailService,
    IHostEnvironment environment,
    CancellationToken cancellationToken) =>
{
    var email = NormalizeEmail(request.Email);
    var user = await db.Users.Find(x => x.Email == email).FirstOrDefaultAsync(cancellationToken);
    if (user is null || user.IsVerified) return Results.Ok(new { success = true });

    var code = RandomNumberGenerator.GetInt32(0, 1_000_000).ToString("D6");
    await db.VerificationCodes.UpdateManyAsync(
        x => x.UserId == user.Id && x.UsedAt == null,
        Builders<VerificationCode>.Update.Set(x => x.UsedAt, DateTime.UtcNow),
        cancellationToken: cancellationToken);
    await db.VerificationCodes.InsertOneAsync(new VerificationCode
    {
        UserId = user.Id,
        CodeHash = AuthService.HashToken(code),
        ExpiresAt = DateTime.UtcNow.AddMinutes(15)
    }, cancellationToken: cancellationToken);
    var delivered = await emailService.SendVerificationCodeAsync(user.Email, code, cancellationToken);
    if (!delivered && !environment.IsDevelopment())
        return Error(StatusCodes.Status503ServiceUnavailable, "Não foi possível enviar o código por e-mail. Tente novamente em alguns instantes.");
    var response = new JsonObject { ["success"] = true };
    if (!delivered && environment.IsDevelopment()) response["dev_otp"] = code;
    return Results.Json(response);
});

auth.MapPost("/login", async (
    LoginRequest request,
    MongoDbContext db,
    AuthService authService,
    CancellationToken cancellationToken) =>
{
    var email = NormalizeEmail(request.Email);
    var user = await db.Users.Find(x => x.Email == email).FirstOrDefaultAsync(cancellationToken);
    if (user is null || !AuthService.VerifyPassword(user, request.Password ?? string.Empty))
        return Error(StatusCodes.Status401Unauthorized, "E-mail ou senha inválidos.");
    if (!user.IsVerified) return Error(StatusCodes.Status403Forbidden, "Confirme seu e-mail antes de entrar.");
    if (user.Disabled) return Error(StatusCodes.Status403Forbidden, "Este usuário está desabilitado.");

    var session = await authService.CreateSessionAsync(user, cancellationToken);
    return Results.Json(new JsonObject
    {
        ["access_token"] = session.Token,
        ["expires_at"] = session.ExpiresAt.ToString("O"),
        ["user"] = AuthService.ToResponse(user)
    });
});

auth.MapGet("/me", async (
    HttpContext context,
    AuthService authService,
    MongoDbContext db,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");

    if (user.CompanyId is not null && !user.DonoDoSaas)
    {
        var company = await db.EntityRecords
            .Find(x => x.EntityName == "Company" && x.Id == user.CompanyId)
            .FirstOrDefaultAsync(cancellationToken);
        var status = company is null ? null : (JsonNode.Parse(company.DataJson) as JsonObject)?["access_status"]?.GetValue<string>();
        if (status is "blocked" or "suspended") return Error(StatusCodes.Status403Forbidden, "O acesso desta empresa está bloqueado.");
    }

    return Results.Json(AuthService.ToResponse(user));
});

auth.MapPatch("/me", async (
    HttpContext context,
    JsonObject patch,
    AuthService authService,
    EntityService entityService,
    MongoDbContext db,
    CancellationToken cancellationToken) =>
{
    var current = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (current is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    var user = await db.Users.Find(x => x.Id == current.Id).FirstAsync(cancellationToken);

    if (patch["full_name"] is JsonValue fullName) user.FullName = fullName.GetValue<string>();
    if (patch["company_id"] is JsonValue companyValue)
    {
        var companyId = companyValue.GetValue<string>();
        if (!await entityService.UserCanJoinCompanyAsync(companyId, user, cancellationToken))
            return Error(StatusCodes.Status403Forbidden, "O usuário não pertence a esta empresa.");
        user.CompanyId = companyId;
    }
    user.UpdatedDate = DateTime.UtcNow;
    await db.Users.ReplaceOneAsync(x => x.Id == user.Id, user, cancellationToken: cancellationToken);
    return Results.Json(AuthService.ToResponse(user));
});

auth.MapPost("/logout", async (
    HttpContext context,
    AuthService authService,
    CancellationToken cancellationToken) =>
{
    await authService.RevokeCurrentSessionAsync(context, cancellationToken);
    return Results.Ok(new { success = true });
});

auth.MapPost("/password/request", async (
    EmailRequest request,
    MongoDbContext db,
    EmailService emailService,
    IHostEnvironment environment,
    CancellationToken cancellationToken) =>
{
    var email = NormalizeEmail(request.Email);
    var user = await db.Users.Find(x => x.Email == email).FirstOrDefaultAsync(cancellationToken);
    if (user is null) return Results.Ok(new { success = true });

    var rawToken = Convert.ToBase64String(RandomNumberGenerator.GetBytes(48))
        .TrimEnd('=').Replace('+', '-').Replace('/', '_');
    await db.PasswordResetTokens.InsertOneAsync(new PasswordResetToken
    {
        UserId = user.Id,
        TokenHash = AuthService.HashToken(rawToken),
        ExpiresAt = DateTime.UtcNow.AddMinutes(30)
    }, cancellationToken: cancellationToken);
    var delivered = await emailService.SendPasswordResetAsync(user.Email, rawToken, cancellationToken);
    var response = new JsonObject { ["success"] = true };
    if (!delivered && environment.IsDevelopment()) response["dev_reset_token"] = rawToken;
    return Results.Json(response);
});

auth.MapPost("/password/reset", async (
    ResetPasswordRequest request,
    MongoDbContext db,
    CancellationToken cancellationToken) =>
{
    if (request.NewPassword?.Length < 8)
        return Error(StatusCodes.Status422UnprocessableEntity, "A senha deve ter pelo menos 8 caracteres.");

    var tokenHash = AuthService.HashToken(request.ResetToken ?? string.Empty);
    var now = DateTime.UtcNow;
    var reset = await db.PasswordResetTokens.FindOneAndUpdateAsync(
        x => x.TokenHash == tokenHash && x.UsedAt == null && x.ExpiresAt > now,
        Builders<PasswordResetToken>.Update.Set(x => x.UsedAt, now),
        new FindOneAndUpdateOptions<PasswordResetToken> { ReturnDocument = ReturnDocument.After },
        cancellationToken);
    if (reset is null)
        return Error(StatusCodes.Status400BadRequest, "Token inválido ou expirado.");

    var user = await db.Users.Find(x => x.Id == reset.UserId).FirstAsync(cancellationToken);
    var (passwordHash, passwordSalt) = AuthService.HashPassword(request.NewPassword!);
    user.PasswordHash = passwordHash;
    user.PasswordSalt = passwordSalt;
    user.UpdatedDate = DateTime.UtcNow;
    await db.Users.ReplaceOneAsync(x => x.Id == user.Id, user, cancellationToken: cancellationToken);
    await db.Sessions.DeleteManyAsync(x => x.UserId == user.Id, cancellationToken);
    return Results.Ok(new { success = true });
});

auth.MapGet("/oauth/google/start", async (
    string? returnUrl,
    string? client,
    HttpContext context,
    MongoDbContext db,
    IConfiguration configuration,
    CancellationToken cancellationToken) =>
{
    var clientId = configuration["Authentication:Google:ClientId"];
    if (string.IsNullOrWhiteSpace(clientId))
        return Error(StatusCodes.Status501NotImplemented, "O login com Google ainda não foi configurado.");

    var state = Convert.ToBase64String(RandomNumberGenerator.GetBytes(32)).TrimEnd('=').Replace('+', '-').Replace('/', '_');
    var safeReturnUrl = SafeFrontendReturnUrl(
        returnUrl,
        configuration,
        string.Equals(client, "android", StringComparison.OrdinalIgnoreCase));
    await db.OAuthStates.InsertOneAsync(new OAuthState
    {
        StateHash = AuthService.HashToken(state),
        ReturnUrl = safeReturnUrl,
        ExpiresAt = DateTime.UtcNow.AddMinutes(10)
    }, cancellationToken: cancellationToken);

    var redirectUri = configuration["Authentication:Google:RedirectUri"]
        ?? $"{context.Request.Scheme}://{context.Request.Host}/api/auth/oauth/google/callback";
    var googleUrl = "https://accounts.google.com/o/oauth2/v2/auth?" + BuildQuery(new Dictionary<string, string?>
    {
        ["client_id"] = clientId,
        ["redirect_uri"] = redirectUri,
        ["response_type"] = "code",
        ["scope"] = "openid email profile",
        ["state"] = state,
        ["prompt"] = "select_account"
    });
    return Results.Redirect(googleUrl);
});

auth.MapGet("/oauth/google/callback", async (
    string? code,
    string? state,
    HttpContext context,
    MongoDbContext db,
    AuthService authService,
    IHttpClientFactory httpClientFactory,
    IConfiguration configuration,
    CancellationToken cancellationToken) =>
{
    if (string.IsNullOrWhiteSpace(code) || string.IsNullOrWhiteSpace(state))
        return Error(StatusCodes.Status400BadRequest, "Resposta OAuth inválida.");

    var stateHash = AuthService.HashToken(state);
    var storedState = await db.OAuthStates.Find(x => x.StateHash == stateHash).FirstOrDefaultAsync(cancellationToken);
    if (storedState is null || storedState.ExpiresAt <= DateTime.UtcNow)
        return Error(StatusCodes.Status400BadRequest, "Estado OAuth inválido ou expirado.");
    await db.OAuthStates.DeleteOneAsync(x => x.Id == storedState.Id, cancellationToken);

    var clientId = configuration["Authentication:Google:ClientId"];
    var clientSecret = configuration["Authentication:Google:ClientSecret"];
    var redirectUri = configuration["Authentication:Google:RedirectUri"]
        ?? $"{context.Request.Scheme}://{context.Request.Host}/api/auth/oauth/google/callback";
    if (string.IsNullOrWhiteSpace(clientId) || string.IsNullOrWhiteSpace(clientSecret))
        return Error(StatusCodes.Status501NotImplemented, "O login com Google ainda não foi configurado.");

    var client = httpClientFactory.CreateClient();
    using var tokenResponse = await client.PostAsync("https://oauth2.googleapis.com/token", new FormUrlEncodedContent(new Dictionary<string, string>
    {
        ["client_id"] = clientId,
        ["client_secret"] = clientSecret,
        ["code"] = code,
        ["redirect_uri"] = redirectUri,
        ["grant_type"] = "authorization_code"
    }), cancellationToken);
    if (!tokenResponse.IsSuccessStatusCode) return Error(StatusCodes.Status502BadGateway, "O Google recusou a autenticação.");

    var tokenJson = JsonNode.Parse(await tokenResponse.Content.ReadAsStringAsync(cancellationToken)) as JsonObject;
    var googleAccessToken = tokenJson?["access_token"]?.GetValue<string>();
    if (string.IsNullOrWhiteSpace(googleAccessToken)) return Error(StatusCodes.Status502BadGateway, "O Google não retornou um token válido.");

    using var profileRequest = new HttpRequestMessage(HttpMethod.Get, "https://openidconnect.googleapis.com/v1/userinfo");
    profileRequest.Headers.Authorization = new AuthenticationHeaderValue("Bearer", googleAccessToken);
    using var profileResponse = await client.SendAsync(profileRequest, cancellationToken);
    if (!profileResponse.IsSuccessStatusCode) return Error(StatusCodes.Status502BadGateway, "Não foi possível obter o perfil do Google.");

    var profile = JsonNode.Parse(await profileResponse.Content.ReadAsStringAsync(cancellationToken)) as JsonObject;
    var googleSubject = profile?["sub"]?.GetValue<string>();
    var email = NormalizeEmail(profile?["email"]?.GetValue<string>() ?? string.Empty);
    if (string.IsNullOrWhiteSpace(googleSubject) || !IsValidEmail(email))
        return Error(StatusCodes.Status502BadGateway, "O perfil do Google não contém um e-mail válido.");

    var user = await db.Users
        .Find(x => x.GoogleSubject == googleSubject || x.Email == email)
        .FirstOrDefaultAsync(cancellationToken);
    if (user is null)
    {
        user = new AppUser
        {
            Email = email,
            FullName = profile?["name"]?.GetValue<string>(),
            GoogleSubject = googleSubject,
            IsVerified = true,
            Role = "user",
            DonoDoSaas = false
        };
        await db.Users.InsertOneAsync(user, cancellationToken: cancellationToken);
    }
    else
    {
        if (user.Disabled) return Error(StatusCodes.Status403Forbidden, "Este usuário está desabilitado.");
        user.GoogleSubject ??= googleSubject;
        user.FullName ??= profile?["name"]?.GetValue<string>();
        user.IsVerified = true;
        user.UpdatedDate = DateTime.UtcNow;
        await db.Users.ReplaceOneAsync(x => x.Id == user.Id, user, cancellationToken: cancellationToken);
    }
    var ticket = Convert.ToBase64String(RandomNumberGenerator.GetBytes(48))
        .TrimEnd('=').Replace('+', '-').Replace('/', '_');
    await db.OAuthCompletions.InsertOneAsync(new OAuthCompletion
    {
        TicketHash = AuthService.HashToken(ticket),
        UserId = user.Id,
        ExpiresAt = DateTime.UtcNow.AddMinutes(2)
    }, cancellationToken: cancellationToken);
    return Results.Redirect(AppendQuery(storedState.ReturnUrl, "oauth_ticket", ticket));
});

auth.MapPost("/oauth/exchange", async (
    JsonObject body,
    MongoDbContext db,
    AuthService authService,
    CancellationToken cancellationToken) =>
{
    var ticket = body["ticket"]?.ToString() ?? string.Empty;
    if (ticket.Length < 32) return Error(StatusCodes.Status400BadRequest, "Login Google inválido ou expirado.");
    var now = DateTime.UtcNow;
    var completion = await db.OAuthCompletions.FindOneAndUpdateAsync(
        x => x.TicketHash == AuthService.HashToken(ticket) && x.UsedAt == null && x.ExpiresAt > now,
        Builders<OAuthCompletion>.Update.Set(x => x.UsedAt, now),
        new FindOneAndUpdateOptions<OAuthCompletion> { ReturnDocument = ReturnDocument.After },
        cancellationToken);
    if (completion is null) return Error(StatusCodes.Status400BadRequest, "Login Google inválido ou expirado.");

    var user = await db.Users.Find(x => x.Id == completion.UserId).FirstOrDefaultAsync(cancellationToken);
    if (user is null || user.Disabled) return Error(StatusCodes.Status403Forbidden, "Esta conta não pode entrar no sistema.");
    var session = await authService.CreateSessionAsync(user, cancellationToken);
    return Results.Json(new JsonObject
    {
        ["access_token"] = session.Token,
        ["expires_at"] = session.ExpiresAt.ToString("O"),
        ["user"] = AuthService.ToResponse(user)
    });
});

app.MapPost("/api/license/offline", async (
    OfflineLicenseRequest request,
    HttpContext context,
    AuthService authService,
    MongoDbContext db,
    OfflineLicenseService licenseService,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    if (string.IsNullOrWhiteSpace(user.CompanyId))
        return Error(StatusCodes.Status422UnprocessableEntity, "Conclua o cadastro da empresa.");
    if (string.IsNullOrWhiteSpace(request.DeviceId))
        return Error(StatusCodes.Status422UnprocessableEntity, "Identificação do dispositivo ausente.");

    var company = await db.EntityRecords
        .Find(x => x.EntityName == "Company" && x.Id == user.CompanyId && x.DeletedAt == null)
        .FirstOrDefaultAsync(cancellationToken);
    var companyData = company is null ? null : JsonNode.Parse(company.DataJson) as JsonObject;
    var plan = companyData?["plan_tier"]?.ToString()?.ToLowerInvariant() ?? "free";
    var allowed = user.DonoDoSaas || plan is "pro" or "premium" or "enterprise";
    if (!allowed)
        return Error(StatusCodes.Status403Forbidden, "Modo Local é um recurso disponível em um plano específico.");

    var expiresAt = DateTime.UtcNow.AddDays(30);
    var token = licenseService.Issue(user.Id, user.CompanyId, request.DeviceId.Trim(), expiresAt);
    return Results.Ok(new { license = token, expires_at = expiresAt });
});

var entities = app.MapGroup("/api/entities");

app.MapGet("/api/sync/changes", async (
    string? since,
    HttpContext context,
    AuthService authService,
    EntityService entityService,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    var parsedSince = DateTime.TryParse(since, out var value)
        ? value.ToUniversalTime()
        : DateTime.UnixEpoch;
    var result = await entityService.ChangesAsync(user, parsedSince, cancellationToken);
    return Results.Json(new JsonObject
    {
        ["server_time"] = DateTime.UtcNow.ToString("O"),
        ["items"] = JsonSerializer.SerializeToNode(result)
    });
});

entities.MapGet("/{entity}", async (
    string entity,
    string? sort,
    int? limit,
    int? skip,
    HttpContext context,
    AuthService authService,
    EntityService entityService,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    if (!entityService.TryResolve(entity, out var canonical)) return Error(StatusCodes.Status404NotFound, "Entidade desconhecida.");
    var result = await entityService.ListAsync(canonical, user, null, sort, limit ?? 500, skip ?? 0, cancellationToken);
    return Results.Json(result);
});

entities.MapPost("/{entity}/filter", async (
    string entity,
    EntityFilterRequest request,
    HttpContext context,
    AuthService authService,
    EntityService entityService,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    if (!entityService.TryResolve(entity, out var canonical)) return Error(StatusCodes.Status404NotFound, "Entidade desconhecida.");
    var result = await entityService.ListAsync(
        canonical, user, request.Query, request.Sort, request.Limit ?? 500, request.Skip ?? 0, cancellationToken);
    return Results.Json(result);
});

entities.MapGet("/{entity}/{id}", async (
    string entity,
    string id,
    HttpContext context,
    AuthService authService,
    EntityService entityService,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    if (!entityService.TryResolve(entity, out var canonical)) return Error(StatusCodes.Status404NotFound, "Entidade desconhecida.");
    var result = await entityService.GetAsync(canonical, id, user, cancellationToken);
    return result is null ? Error(StatusCodes.Status404NotFound, "Registro não encontrado.") : Results.Json(result);
});

entities.MapPost("/{entity}", async (
    string entity,
    JsonObject body,
    HttpContext context,
    AuthService authService,
    EntityService entityService,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    if (!entityService.TryResolve(entity, out var canonical)) return Error(StatusCodes.Status404NotFound, "Entidade desconhecida.");
    var result = await entityService.CreateAsync(canonical, body, user, cancellationToken);
    return Results.Json(result, statusCode: StatusCodes.Status201Created);
});

entities.MapPatch("/{entity}/{id}", async (
    string entity,
    string id,
    JsonObject body,
    HttpContext context,
    AuthService authService,
    EntityService entityService,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    if (!entityService.TryResolve(entity, out var canonical)) return Error(StatusCodes.Status404NotFound, "Entidade desconhecida.");
    var previousProduct = string.Equals(canonical, "Product", StringComparison.Ordinal)
        ? await entityService.GetAsync(canonical, id, user, cancellationToken)
        : null;
    var result = await entityService.UpdateAsync(canonical, id, body, user, cancellationToken);
    if (result is not null && previousProduct is not null)
    {
        foreach (var uploadField in new[] { "image_url", "model_3mf_url" })
        {
            var previousUploadUrl = previousProduct[uploadField]?.ToString();
            var currentUploadUrl = result[uploadField]?.ToString();
            if (string.IsNullOrWhiteSpace(previousUploadUrl) ||
                string.Equals(previousUploadUrl, currentUploadUrl, StringComparison.Ordinal))
                continue;

            var fileIsShared = await entityService.FieldValueExistsAsync(
                "Product", uploadField, previousUploadUrl, user, cancellationToken);
            if (!fileIsShared)
            {
                try
                {
                    LocalUploadStorage.TryDeleteForCompany(
                        previousUploadUrl,
                        context.Request.Host.Host,
                        uploadsDirectory,
                        user.CompanyId ?? string.Empty);
                }
                catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
                {
                    app.Logger.LogWarning(
                        exception,
                        "O arquivo anterior ({UploadField}) do produto {ProductId} não pôde ser removido.",
                        uploadField,
                        id);
                }
            }
        }
    }
    return result is null ? Error(StatusCodes.Status404NotFound, "Registro não encontrado.") : Results.Json(result);
});

entities.MapDelete("/{entity}/{id}", async (
    string entity,
    string id,
    HttpContext context,
    AuthService authService,
    EntityService entityService,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    if (!entityService.TryResolve(entity, out var canonical)) return Error(StatusCodes.Status404NotFound, "Entidade desconhecida.");
    var product = string.Equals(canonical, "Product", StringComparison.Ordinal)
        ? await entityService.GetAsync(canonical, id, user, cancellationToken)
        : null;
    var deleted = await entityService.DeleteAsync(canonical, id, user, cancellationToken);
    if (!deleted) return Error(StatusCodes.Status404NotFound, "Registro não encontrado.");

    var deletedUploadCount = 0;
    foreach (var uploadField in new[] { "image_url", "model_3mf_url" })
    {
        var uploadUrl = product?[uploadField]?.ToString();
        if (string.IsNullOrWhiteSpace(uploadUrl)) continue;
        var fileIsShared = await entityService.FieldValueExistsAsync(
            "Product", uploadField, uploadUrl, user, cancellationToken);
        if (!fileIsShared)
        {
            try
            {
                if (LocalUploadStorage.TryDeleteForCompany(
                    uploadUrl,
                    context.Request.Host.Host,
                    uploadsDirectory,
                    user.CompanyId ?? string.Empty))
                    deletedUploadCount++;
            }
            catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
            {
                app.Logger.LogWarning(
                    exception,
                    "O produto {ProductId} foi excluído, mas seu arquivo {UploadField} não pôde ser removido.",
                    uploadField,
                    id);
            }
        }
    }

    return Results.Ok(new { success = true, deletedUploadCount });
});

app.MapPost("/api/files", async (
    HttpContext context,
    AuthService authService,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    if (user.CompanyId is null)
        return Error(StatusCodes.Status422UnprocessableEntity, "Conclua o cadastro da loja antes de enviar arquivos.");
    if (!context.Request.HasFormContentType) return Error(StatusCodes.Status400BadRequest, "Envie o arquivo como multipart/form-data.");

    var form = await context.Request.ReadFormAsync(cancellationToken);
    var file = form.Files.GetFile("file");
    if (file is null || file.Length == 0) return Error(StatusCodes.Status400BadRequest, "Arquivo ausente.");
    if (file.Length > 100 * 1024 * 1024) return Error(StatusCodes.Status413PayloadTooLarge, "O arquivo excede o limite de 100 MB.");
    var isImage = IsSupportedImageExtension(file.FileName);
    var is3mf = IsSupported3mfExtension(file.FileName);
    if (!isImage && !is3mf)
        return Error(StatusCodes.Status415UnsupportedMediaType, "Envie uma imagem JPG, JFIF, PNG, WEBP, GIF ou BMP, ou um modelo 3MF.");

    var stored = await SaveUploadedFileAsync(
        file.FileName,
        file.OpenReadStream(),
        uploadsDirectory,
        cancellationToken,
        LocalUploadStorage.CompanySubdirectory(user.CompanyId),
        requireImage: isImage,
        require3mf: is3mf);
    var url = AbsoluteUploadUrl(context, stored.RelativePath);
    return Results.Json(new JsonObject { ["file_url"] = url });
}).RequireRateLimiting("upload");

app.MapPost("/api/products/optimize-existing-images", async (
    HttpContext context,
    AuthService authService,
    EntityService entityService,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    if (user.CompanyId is null)
        return Error(StatusCodes.Status422UnprocessableEntity, "Conclua o cadastro da loja antes de otimizar imagens.");

    var products = await entityService.ListAsync("Product", user, null, null, 5000, 0, cancellationToken);
    var optimized = 0;
    var skipped = 0;
    foreach (var product in products)
    {
        var imageUrl = product["image_url"]?.ToString() ?? string.Empty;
        if (!imageUrl.EndsWith(".webp", StringComparison.OrdinalIgnoreCase) ||
            !LocalUploadStorage.TryResolvePath(imageUrl, context.Request.Host.Host, uploadsDirectory, out var sourcePath) ||
            !LocalUploadStorage.BelongsToCompany(sourcePath, user.CompanyId, uploadsDirectory))
        {
            skipped++;
            continue;
        }

        var targetPath = Path.Combine(
            Path.GetDirectoryName(sourcePath) ?? uploadsDirectory,
            $"{Path.GetFileNameWithoutExtension(sourcePath)}_otimizada.jpg");
        if (!File.Exists(targetPath))
        {
            await using var source = File.OpenRead(sourcePath);
            using var image = await Image.LoadAsync(source, cancellationToken);
            image.Mutate(operation => operation.Resize(new ResizeOptions
            {
                Mode = ResizeMode.Max,
                Size = new Size(1600, 1600)
            }));
            await image.SaveAsync(targetPath, new JpegEncoder { Quality = 84 }, cancellationToken);
        }

        var relativePath = Path.GetRelativePath(uploadsDirectory, targetPath).Replace('\\', '/');
        var optimizedUrl = AbsoluteUploadUrl(context, relativePath);
        var updated = await entityService.UpdateAsync("Product", product["id"]?.ToString() ?? string.Empty, new JsonObject
        {
            ["image_url"] = optimizedUrl
        }, user, cancellationToken);
        if (updated is null)
        {
            skipped++;
            continue;
        }

        // A nova imagem já está salva e vinculada ao produto. Somente neste
        // ponto o WebP antigo pode ser excluído com segurança.
        File.Delete(sourcePath);
        optimized++;
    }
    return Results.Ok(new { optimized, skipped });
}).RequireRateLimiting("upload");

app.MapPost("/api/files/delete", async (
    JsonObject body,
    HttpContext context,
    AuthService authService,
    EntityService entityService,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    if (user.CompanyId is null)
        return Error(StatusCodes.Status422UnprocessableEntity, "Conclua o cadastro da loja antes de remover arquivos.");

    var fileUrl = body["file_url"]?.ToString() ?? string.Empty;
    if (!LocalUploadStorage.TryResolvePath(
            fileUrl,
            context.Request.Host.Host,
            uploadsDirectory,
            out var filePath))
        return Results.Ok(new { success = true, deleted = false });

    if (!LocalUploadStorage.BelongsToCompany(filePath, user.CompanyId, uploadsDirectory))
        return Error(StatusCodes.Status403Forbidden, "O arquivo não pertence à sua loja.");

    var fileIsShared = await entityService.FieldValueExistsAsync(
            "Product", "image_url", fileUrl, user, cancellationToken) ||
        await entityService.FieldValueExistsAsync(
            "Product", "model_3mf_url", fileUrl, user, cancellationToken);
    if (fileIsShared)
        return Results.Ok(new { success = true, deleted = false, inUse = true });

    try
    {
        var deleted = File.Exists(filePath);
        if (deleted) File.Delete(filePath);
        return Results.Ok(new { success = true, deleted });
    }
    catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
    {
        app.Logger.LogWarning(exception, "O arquivo temporário {FilePath} não pôde ser removido.", filePath);
        return Error(StatusCodes.Status500InternalServerError, "Não foi possível remover o arquivo.");
    }
});

app.MapPost("/api/functions/uploadToOneDrive", async (
    JsonObject body,
    HttpContext context,
    AuthService authService,
    IHttpClientFactory httpClientFactory,
    IConfiguration configuration,
    CancellationToken cancellationToken) =>
{
    var user = await authService.GetCurrentUserAsync(context, cancellationToken);
    if (user is null) return Error(StatusCodes.Status401Unauthorized, "Autenticação necessária.");
    if (user.CompanyId is null)
        return Error(StatusCodes.Status422UnprocessableEntity, "Conclua o cadastro da loja antes de enviar arquivos.");

    var fileName = body["fileName"]?.GetValue<string>();
    var base64 = body["base64"]?.GetValue<string>();
    var mimeType = body["mimeType"]?.GetValue<string>() ?? "application/octet-stream";
    if (string.IsNullOrWhiteSpace(fileName) || string.IsNullOrWhiteSpace(base64))
        return Error(StatusCodes.Status400BadRequest, "fileName e base64 são obrigatórios.");

    byte[] bytes;
    try { bytes = Convert.FromBase64String(base64); }
    catch (FormatException) { return Error(StatusCodes.Status400BadRequest, "O conteúdo base64 é inválido."); }
    if (bytes.Length > 25 * 1024 * 1024) return Error(StatusCodes.Status413PayloadTooLarge, "O arquivo excede o limite de 25 MB.");
    if (!IsSupportedImage(fileName, bytes))
        return Error(StatusCodes.Status415UnsupportedMediaType, "Envie uma imagem JPG, JFIF, PNG, WEBP, GIF ou BMP válida.");

    var oneDriveToken = configuration["OneDrive:AccessToken"];
    if (!string.IsNullOrWhiteSpace(oneDriveToken))
    {
        var safeName = SafeFileName(fileName);
        var uniqueName = $"{DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()}_{safeName}";
        var companyFolder = Path.GetFileName(LocalUploadStorage.CompanySubdirectory(user.CompanyId));
        var requestUrl = $"https://graph.microsoft.com/v1.0/me/drive/root:/GabiruSystem/companies/{companyFolder}/products/{Uri.EscapeDataString(uniqueName)}:/content";
        using var uploadRequest = new HttpRequestMessage(HttpMethod.Put, requestUrl);
        uploadRequest.Headers.Authorization = new AuthenticationHeaderValue("Bearer", oneDriveToken);
        uploadRequest.Content = new ByteArrayContent(bytes);
        uploadRequest.Content.Headers.ContentType = MediaTypeHeaderValue.Parse(mimeType);
        using var uploadResponse = await httpClientFactory.CreateClient().SendAsync(uploadRequest, cancellationToken);
        if (!uploadResponse.IsSuccessStatusCode)
            return Error(StatusCodes.Status502BadGateway, $"O OneDrive recusou o upload ({(int)uploadResponse.StatusCode}).");

        var item = JsonNode.Parse(await uploadResponse.Content.ReadAsStringAsync(cancellationToken)) as JsonObject;
        return Results.Json(new JsonObject
        {
            ["url"] = item?["@microsoft.graph.downloadUrl"]?.GetValue<string>(),
            ["itemId"] = item?["id"]?.GetValue<string>(),
            ["name"] = item?["name"]?.GetValue<string>()
        });
    }

    await using var stream = new MemoryStream(bytes, writable: false);
    var local = await SaveUploadedFileAsync(
        fileName,
        stream,
        uploadsDirectory,
        cancellationToken,
        LocalUploadStorage.CompanySubdirectory(user.CompanyId));
    return Results.Json(new JsonObject
    {
        ["url"] = AbsoluteUploadUrl(context, local.RelativePath),
        ["itemId"] = local.StoredName,
        ["name"] = fileName,
        ["storage"] = "local"
    });
}).RequireRateLimiting("upload");

app.Run();

static object PublicAsaasPayment(SaasPayment payment) => new
{
    id = payment.Id,
    planTier = payment.PlanTier,
    amount = payment.Amount,
    status = payment.Status,
    recurring = !string.IsNullOrWhiteSpace(payment.ProviderSubscriptionId),
    willRenew = !string.IsNullOrWhiteSpace(payment.ProviderSubscriptionId) && payment.Status != "CANCELLED",
    dueDate = payment.DueDate ?? payment.CreatedDate.AddDays(7),
    planExpiresAt = payment.PlanExpiresAt,
    paidAt = payment.PaidAt,
    cancelledAt = payment.CancelledAt,
    createdDate = payment.CreatedDate
};

static IResult Error(int statusCode, string message) =>
    Results.Json(new { error = message, message }, statusCode: statusCode);

static bool IsValidCpfCnpj(string value)
{
    if (value.Length is not (11 or 14) || value.Distinct().Count() == 1) return false;
    var digits = value.Select(character => character - '0').ToArray();
    if (value.Length == 11)
    {
        var first = Enumerable.Range(0, 9).Sum(index => digits[index] * (10 - index));
        var firstDigit = first % 11 < 2 ? 0 : 11 - first % 11;
        var second = Enumerable.Range(0, 10).Sum(index => digits[index] * (11 - index));
        var secondDigit = second % 11 < 2 ? 0 : 11 - second % 11;
        return digits[9] == firstDigit && digits[10] == secondDigit;
    }
    var firstWeights = new[] { 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2 };
    var firstSum = firstWeights.Select((weight, index) => weight * digits[index]).Sum();
    var firstCheck = firstSum % 11 < 2 ? 0 : 11 - firstSum % 11;
    var secondWeights = new[] { 6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2 };
    var secondSum = secondWeights.Select((weight, index) => weight * digits[index]).Sum();
    var secondCheck = secondSum % 11 < 2 ? 0 : 11 - secondSum % 11;
    return digits[12] == firstCheck && digits[13] == secondCheck;
}

static async Task WriteErrorAsync(HttpContext context, int statusCode, string message)
{
    if (context.Response.HasStarted) return;
    context.Response.StatusCode = statusCode;
    context.Response.ContentType = "application/json; charset=utf-8";
    await context.Response.WriteAsJsonAsync(new { error = message, message });
}

static async Task WriteJsonErrorAsync(
    HttpContext context,
    int statusCode,
    string message,
    JsonObject details)
{
    if (context.Response.HasStarted) return;
    details["error"] = message;
    details["message"] = message;
    context.Response.StatusCode = statusCode;
    context.Response.ContentType = "application/json; charset=utf-8";
    await context.Response.WriteAsJsonAsync(details);
}

static string NormalizeEmail(string? email) => (email ?? string.Empty).Trim().ToLowerInvariant();

static string NormalizeOtpCode(string? code) =>
    string.Concat((code ?? string.Empty).Where(character => character is >= '0' and <= '9'));

static bool IsValidEmail(string email)
{
    try { return new MailAddress(email).Address == email; }
    catch (FormatException) { return false; }
}

static string BuildQuery(IReadOnlyDictionary<string, string?> values) =>
    string.Join("&", values.Where(x => x.Value is not null)
        .Select(x => $"{Uri.EscapeDataString(x.Key)}={Uri.EscapeDataString(x.Value!)}"));

static string SafeFrontendReturnUrl(string? requestedUrl, IConfiguration configuration, bool androidClient = false)
{
    const string androidOAuthCallback = "gabirusystem://oauth/callback";
    if (androidClient) return androidOAuthCallback;
    var frontendBaseUrl = configuration["Frontend:BaseUrl"]?.TrimEnd('/') ?? "http://localhost:5173";
    var frontendUri = new Uri(frontendBaseUrl);
    if (string.IsNullOrWhiteSpace(requestedUrl)) return $"{frontendBaseUrl}/dashboard";

    if (string.Equals(requestedUrl, androidOAuthCallback, StringComparison.OrdinalIgnoreCase))
        return androidOAuthCallback;

    if (Uri.TryCreate(requestedUrl, UriKind.Relative, out var relative) && requestedUrl.StartsWith('/') && !requestedUrl.StartsWith("//"))
        return new Uri(frontendUri, relative).ToString();
    if (Uri.TryCreate(requestedUrl, UriKind.Absolute, out var absolute) && absolute.GetLeftPart(UriPartial.Authority) == frontendUri.GetLeftPart(UriPartial.Authority))
        return absolute.ToString();
    return $"{frontendBaseUrl}/dashboard";
}

static string AppendQuery(string url, string key, string value)
{
    var fragmentIndex = url.IndexOf('#');
    var fragment = fragmentIndex >= 0 ? url[fragmentIndex..] : string.Empty;
    var baseUrl = fragmentIndex >= 0 ? url[..fragmentIndex] : url;
    var separator = baseUrl.Contains('?') ? "&" : "?";
    return $"{baseUrl}{separator}{Uri.EscapeDataString(key)}={Uri.EscapeDataString(value)}{fragment}";
}

static (long Bytes, long Files) MeasureDirectory(string path)
{
    if (string.IsNullOrWhiteSpace(path) || !Directory.Exists(path)) return (0, 0);

    long bytes = 0;
    long files = 0;
    var options = new EnumerationOptions
    {
        RecurseSubdirectories = true,
        IgnoreInaccessible = true,
        ReturnSpecialDirectories = false,
        AttributesToSkip = FileAttributes.ReparsePoint
    };
    try
    {
        foreach (var filePath in Directory.EnumerateFiles(path, "*", options))
        {
            try
            {
                bytes += new FileInfo(filePath).Length;
                files++;
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
    }
    catch (IOException) { }
    catch (UnauthorizedAccessException) { }
    return (bytes, files);
}

static long? ResolveStorageLimitBytes(string sku, IConfiguration configuration)
{
    var configured = configuration.GetValue<long?>("Azure:StorageLimitBytes");
    if (configured is > 0) return configured;
    return sku.Equals("Free", StringComparison.OrdinalIgnoreCase) || sku.Equals("F1", StringComparison.OrdinalIgnoreCase)
        ? 1L * 1024 * 1024 * 1024
        : null;
}

static long? ResolveMemoryLimitBytes(string sku)
{
    if (long.TryParse(Environment.GetEnvironmentVariable("WEBSITE_MEMORY_LIMIT_MB"), out var memoryMb) && memoryMb > 0)
        return memoryMb * 1024 * 1024;
    return sku.Equals("Free", StringComparison.OrdinalIgnoreCase) || sku.Equals("F1", StringComparison.OrdinalIgnoreCase)
        ? 1L * 1024 * 1024 * 1024
        : null;
}

static double? Percentage(long used, long? limit) =>
    limit is > 0 ? Math.Round(Math.Clamp((double)used / limit.Value * 100, 0, 100), 1) : null;

static string SafeFileName(string fileName)
{
    var name = Path.GetFileName(fileName);
    name = Regex.Replace(name, "[^a-zA-Z0-9._-]", "_");
    return string.IsNullOrWhiteSpace(name) ? "arquivo.bin" : name;
}

static async Task<(string StoredName, string RelativePath)> SaveUploadedFileAsync(
    string fileName,
    Stream source,
    string uploadsDirectory,
    CancellationToken cancellationToken,
    string? subdirectory = null,
    bool requireImage = false,
    bool require3mf = false)
{
    var safeName = SafeFileName(fileName);
    var leadingBytes = new byte[12];
    var bytesRead = await source.ReadAsync(leadingBytes.AsMemory(), cancellationToken);
    if (requireImage && !IsSupportedImage(safeName, leadingBytes.AsSpan(0, bytesRead)))
        throw new InvalidOperationException("Envie uma imagem JPG, JFIF, PNG, WEBP, GIF ou BMP válida.");
    if (require3mf && !IsValid3mf(safeName, leadingBytes.AsSpan(0, bytesRead)))
        throw new InvalidOperationException("Envie um arquivo 3MF válido.");
    var storedName = $"{Guid.NewGuid():N}_{safeName}";
    var targetDirectory = string.IsNullOrWhiteSpace(subdirectory)
        ? uploadsDirectory
        : Path.Combine(uploadsDirectory, subdirectory);
    Directory.CreateDirectory(targetDirectory);
    var targetPath = Path.Combine(targetDirectory, storedName);
    await using var target = File.Create(targetPath);
    await target.WriteAsync(leadingBytes.AsMemory(0, bytesRead), cancellationToken);
    await source.CopyToAsync(target, cancellationToken);
    var relative = string.IsNullOrWhiteSpace(subdirectory) ? storedName : $"{subdirectory}/{storedName}";
    return (storedName, relative);
}

static bool IsSupportedImageExtension(string fileName) =>
    Path.GetExtension(fileName).ToLowerInvariant() is ".jpg" or ".jpeg" or ".jpe" or ".jfif" or ".png" or ".webp" or ".gif" or ".bmp";

static bool IsSupported3mfExtension(string fileName) =>
    Path.GetExtension(fileName).Equals(".3mf", StringComparison.OrdinalIgnoreCase);

static bool IsValid3mf(string fileName, ReadOnlySpan<byte> content) =>
    IsSupported3mfExtension(fileName) && content.Length >= 4 &&
    content[..2].SequenceEqual("PK"u8) &&
    (content[2] is 0x03 or 0x05 or 0x07) && content[3] is 0x04 or 0x06 or 0x08;

static bool IsSupportedImage(string fileName, ReadOnlySpan<byte> content)
{
    if (!IsSupportedImageExtension(fileName)) return false;
    var extension = Path.GetExtension(fileName).ToLowerInvariant();
    return extension switch
    {
        ".jpg" or ".jpeg" or ".jpe" or ".jfif" => content.Length >= 3 && content[0] == 0xFF && content[1] == 0xD8 && content[2] == 0xFF,
        ".png" => content.Length >= 8 && content[..8].SequenceEqual(new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A }),
        ".gif" => content.Length >= 6 && (content[..6].SequenceEqual("GIF87a"u8) || content[..6].SequenceEqual("GIF89a"u8)),
        ".webp" => content.Length >= 12 && content[..4].SequenceEqual("RIFF"u8) && content.Slice(8, 4).SequenceEqual("WEBP"u8),
        ".bmp" => content.Length >= 2 && content[..2].SequenceEqual("BM"u8),
        _ => false
    };
}

static string AbsoluteUploadUrl(HttpContext context, string relativePath) =>
    $"{context.Request.Scheme}://{context.Request.Host}/uploads/{relativePath.Replace('\\', '/')}";

static JsonObject AppVersionData(EntityRecord record)
{
    try
    {
        return JsonNode.Parse(record.DataJson) as JsonObject ?? new JsonObject();
    }
    catch (JsonException)
    {
        return new JsonObject();
    }
}

static int AppVersionCode(EntityRecord record) =>
    int.TryParse(AppVersionData(record)["version_code"]?.ToString(), out var value) ? value : 0;

static JsonObject PublicAppVersion(EntityRecord record, HttpContext context)
{
    var data = AppVersionData(record);
    var relativeUrl = data["apk_url"]?.ToString() ?? string.Empty;
    var apkUrl = Uri.TryCreate(relativeUrl, UriKind.Absolute, out var absolute)
        ? absolute.ToString()
        : $"{context.Request.Scheme}://{context.Request.Host}/{relativeUrl.TrimStart('/')}";
    return new JsonObject
    {
        ["id"] = record.Id,
        ["latestVersion"] = data["version_name"]?.DeepClone(),
        ["versionName"] = data["version_name"]?.DeepClone(),
        ["versionCode"] = data["version_code"]?.DeepClone(),
        ["minimumVersionCode"] = data["minimum_version_code"]?.DeepClone(),
        ["mandatory"] = data["mandatory"]?.DeepClone(),
        ["level"] = data["level"]?.DeepClone(),
        ["apkUrl"] = apkUrl,
        ["fileSize"] = data["file_size"]?.DeepClone(),
        ["sha256"] = data["sha256"]?.DeepClone(),
        ["releaseNotes"] = data["release_notes"]?.DeepClone(),
        ["publishedAt"] = data["published_at"]?.DeepClone(),
        ["active"] = data["active"]?.DeepClone()
    };
}
