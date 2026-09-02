using System.Globalization;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Nodes;
using Gabiru.Api.Models;

namespace Gabiru.Api.Services;

public sealed class AsaasService(HttpClient httpClient, IConfiguration configuration)
{
    private readonly string apiKey = configuration["Asaas:ApiKey"]?.Trim() ?? string.Empty;
    private readonly string environment = configuration["Asaas:Environment"]?.Trim().ToLowerInvariant() ?? "sandbox";

    public bool IsConfigured => !string.IsNullOrWhiteSpace(apiKey);

    public async Task<AsaasSubscription> CreatePixSubscriptionAsync(
        AppUser user,
        SaasPayment payment,
        string cpfCnpj,
        CancellationToken cancellationToken)
    {
        EnsureConfigured();
        var customer = await FindOrCreateCustomerAsync(user, cpfCnpj, cancellationToken);
        var customerId = customer["id"]?.ToString()
            ?? throw new InvalidOperationException("O Asaas não retornou o cliente criado.");
        var firstDueDate = DateTime.UtcNow.Date.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
        var subscription = await SendAsync("criar a assinatura mensal PIX", HttpMethod.Post, "/subscriptions", new
        {
            customer = customerId,
            billingType = "PIX",
            value = payment.Amount,
            nextDueDate = firstDueDate,
            cycle = "MONTHLY",
            description = $"Gabiru System - Assinatura mensal {PlanCatalog.Get(payment.PlanTier).Name}",
            externalReference = $"gabiru-subscription:{payment.Id}"
        }, cancellationToken);
        var subscriptionId = subscription["id"]?.ToString()
            ?? throw new InvalidOperationException("O Asaas não retornou a assinatura criada.");
        return new AsaasSubscription(customerId, subscriptionId);
    }

    public async Task<AsaasPixCharge> GetPendingSubscriptionChargeAsync(
        string subscriptionId,
        CancellationToken cancellationToken)
    {
        EnsureConfigured();
        JsonObject? latest = null;
        for (var attempt = 0; attempt < 3; attempt++)
        {
            var payments = await SendAsync("consultar a cobrança da assinatura", HttpMethod.Get,
                $"/subscriptions/{Uri.EscapeDataString(subscriptionId)}/payments?limit=10", null, cancellationToken);
            latest = payments["data"]?.AsArray()
                .OfType<JsonObject>()
                .Where(x => x["status"]?.ToString() is "PENDING" or "AWAITING_RISK_ANALYSIS")
                .OrderByDescending(x => x["dueDate"]?.ToString())
                .FirstOrDefault();
            if (latest is not null) break;
            if (attempt < 2) await Task.Delay(TimeSpan.FromMilliseconds(400), cancellationToken);
        }
        var paymentId = latest?["id"]?.ToString();
        if (string.IsNullOrWhiteSpace(paymentId))
            throw new InvalidOperationException("O Asaas criou a assinatura, mas ainda está preparando a primeira cobrança. Atualize esta tela em alguns segundos.");
        return await GetPixChargeAsync(paymentId, cancellationToken);
    }

    public async Task<AsaasSubscriptionStatus> GetSubscriptionAsync(
        string subscriptionId,
        CancellationToken cancellationToken)
    {
        EnsureConfigured();
        var subscription = await SendAsync("consultar a assinatura", HttpMethod.Get,
            $"/subscriptions/{Uri.EscapeDataString(subscriptionId)}", null, cancellationToken);
        return new AsaasSubscriptionStatus(
            subscription["id"]?.ToString() ?? subscriptionId,
            subscription["status"]?.ToString()?.Trim().ToUpperInvariant() ?? string.Empty,
            subscription["value"]?.GetValue<decimal?>() ?? 0m);
    }

    public async Task CancelSubscriptionAsync(string subscriptionId, CancellationToken cancellationToken)
    {
        EnsureConfigured();
        await SendAsync("cancelar a assinatura", HttpMethod.Delete,
            $"/subscriptions/{Uri.EscapeDataString(subscriptionId)}", null, cancellationToken);
    }

    public async Task CancelPaymentAsync(string paymentId, CancellationToken cancellationToken)
    {
        EnsureConfigured();
        await SendAsync("cancelar a cobrança pendente", HttpMethod.Delete,
            $"/payments/{Uri.EscapeDataString(paymentId)}", null, cancellationToken);
    }

    public async Task<AsaasPixCharge> CreatePixChargeAsync(
        AppUser user,
        SaasPayment payment,
        string cpfCnpj,
        CancellationToken cancellationToken)
    {
        EnsureConfigured();
        var customer = await FindOrCreateCustomerAsync(user, cpfCnpj, cancellationToken);
        var customerId = customer["id"]?.ToString()
            ?? throw new InvalidOperationException("O Asaas não retornou o cliente criado.");

        // A cobrança precisa continuar utilizável por tempo suficiente para o
        // cliente abrir o aplicativo bancário e concluir o PIX. A data é
        // enviada ao Asaas em vez de depender de uma expiração curta do QR.
        var dueDate = DateTime.UtcNow.Date.AddDays(7).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
        var charge = await SendAsync("criar a cobrança PIX", HttpMethod.Post, "/payments", new
        {
            customer = customerId,
            billingType = "PIX",
            value = payment.Amount,
            dueDate,
            description = $"Gabiru System - Plano {PlanCatalog.Get(payment.PlanTier).Name}",
            externalReference = $"gabiru-payment:{payment.Id}"
        }, cancellationToken);
        var chargeId = charge["id"]?.ToString()
            ?? throw new InvalidOperationException("O Asaas não retornou a cobrança criada.");

        // O endpoint do QR pode responder mesmo quando a cobrança foi
        // recusada/cancelada pelo provedor. Confere o estado antes de exibir
        // um código que o banco do cliente recusaria ao escanear.
        var chargeStatus = await SendAsync(
            "consultar a cobrança PIX criada",
            HttpMethod.Get,
            $"/payments/{Uri.EscapeDataString(chargeId)}",
            null,
            cancellationToken);
        var status = chargeStatus["status"]?.ToString()?.Trim().ToUpperInvariant();
        if (status is not "PENDING" and not "AWAITING_RISK_ANALYSIS")
            throw new InvalidOperationException(
                $"O Asaas criou a cobrança com status {status ?? "desconhecido"}. Gere um novo PIX após verificar a conta Asaas.");

        var qr = await SendAsync("gerar o QR Code PIX", HttpMethod.Get, $"/payments/{Uri.EscapeDataString(chargeId)}/pixQrCode", null, cancellationToken);
        return new AsaasPixCharge(
            customerId,
            chargeId,
            qr["payload"]?.ToString() ?? string.Empty,
            qr["encodedImage"]?.ToString() ?? string.Empty,
            charge["invoiceUrl"]?.ToString(),
            charge["dueDate"]?.ToString() ?? dueDate,
            qr["expirationDate"]?.ToString());
    }

    public async Task<AsaasPixCharge> GetPixChargeAsync(
        string paymentId,
        CancellationToken cancellationToken)
    {
        EnsureConfigured();
        var payment = await GetPaymentAsync(paymentId, cancellationToken);
        var status = payment.Status;
        if (status is not "PENDING" and not "AWAITING_RISK_ANALYSIS")
            throw new InvalidOperationException("A cobrança PIX anterior não está mais disponível.");
        var qr = await SendAsync("consultar o QR Code PIX", HttpMethod.Get,
            $"/payments/{Uri.EscapeDataString(paymentId)}/pixQrCode", null, cancellationToken);
        return new AsaasPixCharge(
            payment.CustomerId ?? string.Empty,
            payment.Id,
            qr["payload"]?.ToString() ?? string.Empty,
            qr["encodedImage"]?.ToString() ?? string.Empty,
            payment.InvoiceUrl,
            payment.DueDate?.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture) ?? string.Empty,
            qr["expirationDate"]?.ToString());
    }

    public async Task<AsaasPaymentStatus> GetPaymentAsync(
        string paymentId,
        CancellationToken cancellationToken)
    {
        EnsureConfigured();
        var payment = await SendAsync("consultar a cobrança", HttpMethod.Get,
            $"/payments/{Uri.EscapeDataString(paymentId)}", null, cancellationToken);
        DateTime? dueDate = DateTime.TryParse(payment["dueDate"]?.ToString(), CultureInfo.InvariantCulture,
            DateTimeStyles.AssumeUniversal, out var parsedDueDate) ? parsedDueDate.Date : null;
        return new AsaasPaymentStatus(
            payment["id"]?.ToString() ?? paymentId,
            payment["status"]?.ToString()?.Trim().ToUpperInvariant() ?? string.Empty,
            payment["billingType"]?.ToString()?.Trim().ToUpperInvariant() ?? string.Empty,
            decimal.TryParse(payment["value"]?.ToString(), NumberStyles.Number, CultureInfo.InvariantCulture, out var value) ? value : 0m,
            payment["customer"]?.ToString(),
            payment["invoiceUrl"]?.ToString(),
            dueDate,
            payment["subscription"]?.ToString());
    }

    private async Task<JsonObject> FindOrCreateCustomerAsync(
        AppUser user,
        string cpfCnpj,
        CancellationToken cancellationToken)
    {
        var externalReference = $"gabiru-user:{user.Id}";
        var existing = await SendAsync("consultar o cliente", HttpMethod.Get,
            $"/customers?externalReference={Uri.EscapeDataString(externalReference)}&limit=1", null, cancellationToken);
        var customers = existing["data"]?.AsArray();
        if (customers?.FirstOrDefault() is JsonObject customer) return customer;
        return await SendAsync("criar o cliente", HttpMethod.Post, "/customers", new
        {
            name = user.FullName ?? user.Email,
            email = user.Email,
            cpfCnpj,
            externalReference
        }, cancellationToken);
    }

    private async Task<JsonObject> SendAsync(
        string operation,
        HttpMethod method,
        string path,
        object? body,
        CancellationToken cancellationToken)
    {
        using var request = new HttpRequestMessage(method, BaseUrl + path);
        request.Headers.TryAddWithoutValidation("access_token", apiKey);
        request.Headers.UserAgent.ParseAdd("GabiruSystem/1.3 (+https://gabirusystem.github.io)");
        if (body is not null) request.Content = JsonContent.Create(body);
        using var response = await httpClient.SendAsync(request, cancellationToken);
        var content = await response.Content.ReadAsStringAsync(cancellationToken);
        if (!response.IsSuccessStatusCode)
        {
            var detail = "Verifique os dados informados e a situação da conta Asaas.";
            try
            {
                var payload = JsonNode.Parse(content) as JsonObject;
                detail = payload?["errors"]?.AsArray().FirstOrDefault()?["description"]?.ToString()
                    ?? payload?["message"]?.ToString()
                    ?? detail;
            }
            catch (JsonException) { }
            throw new InvalidOperationException(
                $"O Asaas não conseguiu {operation} ({(int)response.StatusCode}): {detail}");
        }
        return JsonNode.Parse(content) as JsonObject
            ?? throw new InvalidOperationException("Resposta inválida recebida do Asaas.");
    }

    private string BaseUrl => environment == "production"
        ? "https://api.asaas.com/v3"
        : "https://api-sandbox.asaas.com/v3";

    private void EnsureConfigured()
    {
        if (!IsConfigured)
            throw new InvalidOperationException("O Asaas ainda não foi configurado pelo administrador.");
    }
}

public sealed record AsaasPixCharge(
    string CustomerId,
    string PaymentId,
    string Payload,
    string EncodedImage,
    string? InvoiceUrl,
    string DueDate,
    string? ExpiresAt);

public sealed record AsaasSubscription(
    string CustomerId,
    string SubscriptionId);

public sealed record AsaasSubscriptionStatus(
    string Id,
    string Status,
    decimal Value);

public sealed record AsaasPaymentStatus(
    string Id,
    string Status,
    string BillingType,
    decimal Value,
    string? CustomerId,
    string? InvoiceUrl,
    DateTime? DueDate,
    string? SubscriptionId);
