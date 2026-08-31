using System.Net.Http.Headers;
using System.Text;
using System.Text.Json.Nodes;

namespace Gabiru.Api.Services;

public sealed class AzureManagementService(
    IHttpClientFactory httpClientFactory,
    IConfiguration configuration,
    ILogger<AzureManagementService> logger)
{
    private const string ManagementResource = "https://management.azure.com/";

    public async Task<JsonObject> GetUsageAsync(CancellationToken cancellationToken)
    {
        var subscriptionId = configuration["Azure:SubscriptionId"]
            ?? ParseSubscriptionId(Environment.GetEnvironmentVariable("WEBSITE_OWNER_NAME"));
        var resourceGroup = configuration["Azure:ResourceGroup"]
            ?? Environment.GetEnvironmentVariable("WEBSITE_RESOURCE_GROUP");
        var siteName = configuration["Azure:SiteName"]
            ?? Environment.GetEnvironmentVariable("WEBSITE_SITE_NAME");
        if (string.IsNullOrWhiteSpace(subscriptionId) ||
            string.IsNullOrWhiteSpace(resourceGroup) ||
            string.IsNullOrWhiteSpace(siteName))
        {
            return new JsonObject
            {
                ["configured"] = false,
                ["message"] = "Identificação da assinatura ou do App Service indisponível."
            };
        }

        var token = await GetManagedIdentityTokenAsync(cancellationToken);
        if (string.IsNullOrWhiteSpace(token))
        {
            return new JsonObject
            {
                ["configured"] = false,
                ["identity_enabled"] = false,
                ["message"] = "Ative a identidade gerenciada do App Service e conceda as funções Reader e Cost Management Reader."
            };
        }

        var result = new JsonObject
        {
            ["configured"] = true,
            ["identity_enabled"] = true,
            ["resource_group"] = resourceGroup,
            ["site_name"] = siteName,
            ["captured_at"] = DateTimeOffset.UtcNow.ToString("O")
        };
        var client = httpClientFactory.CreateClient();
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", token);
        var resourceId = $"/subscriptions/{Uri.EscapeDataString(subscriptionId)}/resourceGroups/{Uri.EscapeDataString(resourceGroup)}/providers/Microsoft.Web/sites/{Uri.EscapeDataString(siteName)}";

        try
        {
            result["metrics"] = await GetMetricsAsync(client, resourceId, cancellationToken);
        }
        catch (Exception exception) when (exception is HttpRequestException or TaskCanceledException)
        {
            logger.LogWarning(exception, "Não foi possível consultar as métricas oficiais da Azure.");
            result["metrics"] = new JsonObject
            {
                ["available"] = false,
                ["message"] = "A identidade gerenciada ainda não possui permissão Reader para as métricas."
            };
        }

        try
        {
            result["billing"] = await GetBillingAsync(client, subscriptionId, cancellationToken);
        }
        catch (Exception exception) when (exception is HttpRequestException or TaskCanceledException)
        {
            logger.LogWarning(exception, "Não foi possível consultar os custos oficiais da Azure.");
            result["billing"] = new JsonObject
            {
                ["available"] = false,
                ["message"] = "Conceda Cost Management Reader à identidade gerenciada para visualizar o custo real."
            };
        }
        return result;
    }

    private async Task<string?> GetManagedIdentityTokenAsync(CancellationToken cancellationToken)
    {
        var endpoint = Environment.GetEnvironmentVariable("IDENTITY_ENDPOINT");
        var header = Environment.GetEnvironmentVariable("IDENTITY_HEADER");
        if (string.IsNullOrWhiteSpace(endpoint) || string.IsNullOrWhiteSpace(header)) return null;

        var separator = endpoint.Contains('?') ? "&" : "?";
        var uri = $"{endpoint}{separator}resource={Uri.EscapeDataString(ManagementResource)}&api-version=2019-08-01";
        using var request = new HttpRequestMessage(HttpMethod.Get, uri);
        request.Headers.Add("X-IDENTITY-HEADER", header);
        using var response = await httpClientFactory.CreateClient().SendAsync(request, cancellationToken);
        if (!response.IsSuccessStatusCode) return null;
        var json = JsonNode.Parse(await response.Content.ReadAsStringAsync(cancellationToken)) as JsonObject;
        return json?["access_token"]?.ToString();
    }

    private static async Task<JsonObject> GetMetricsAsync(
        HttpClient client,
        string resourceId,
        CancellationToken cancellationToken)
    {
        var end = DateTimeOffset.UtcNow;
        var start = end.AddDays(-7);
        var names = "Requests,Http5xx,CpuTime,AverageMemoryWorkingSet,DataIn,DataOut";
        var url = $"{ManagementResource.TrimEnd('/')}{resourceId}/providers/microsoft.insights/metrics" +
            $"?api-version=2018-01-01&metricnames={Uri.EscapeDataString(names)}" +
            $"&timespan={Uri.EscapeDataString($"{start:O}/{end:O}")}&interval=PT1H";
        using var response = await client.GetAsync(url, cancellationToken);
        response.EnsureSuccessStatusCode();
        var root = JsonNode.Parse(await response.Content.ReadAsStringAsync(cancellationToken)) as JsonObject;
        var values = root?["value"] as JsonArray ?? [];
        var metrics = new JsonObject { ["available"] = true, ["period_days"] = 7 };
        foreach (var node in values.OfType<JsonObject>())
        {
            var name = node["name"]?["value"]?.ToString() ?? string.Empty;
            if (string.IsNullOrWhiteSpace(name)) continue;
            var samples = (node["timeseries"] as JsonArray ?? [])
                .OfType<JsonObject>()
                .SelectMany(series => (series["data"] as JsonArray ?? []).OfType<JsonObject>())
                .ToList();
            var totals = samples.Select(sample => Number(sample["total"])).Where(value => value is not null).Select(value => value!.Value).ToList();
            var averages = samples.Select(sample => Number(sample["average"])).Where(value => value is not null).Select(value => value!.Value).ToList();
            metrics[ToSnakeCase(name)] = new JsonObject
            {
                ["total"] = totals.Count == 0 ? null : Math.Round(totals.Sum(), 2),
                ["average"] = averages.Count == 0 ? null : Math.Round(averages.Average(), 2),
                ["samples"] = samples.Count
            };
        }
        return metrics;
    }

    private static async Task<JsonObject> GetBillingAsync(
        HttpClient client,
        string subscriptionId,
        CancellationToken cancellationToken)
    {
        var url = $"{ManagementResource}subscriptions/{Uri.EscapeDataString(subscriptionId)}/providers/Microsoft.CostManagement/query?api-version=2023-11-01";
        var body = new JsonObject
        {
            ["type"] = "ActualCost",
            ["timeframe"] = "MonthToDate",
            ["dataset"] = new JsonObject
            {
                ["granularity"] = "None",
                ["aggregation"] = new JsonObject
                {
                    ["totalCost"] = new JsonObject
                    {
                        ["name"] = "PreTaxCost",
                        ["function"] = "Sum"
                    }
                }
            }
        };
        using var response = await client.PostAsync(
            url,
            new StringContent(body.ToJsonString(), Encoding.UTF8, "application/json"),
            cancellationToken);
        response.EnsureSuccessStatusCode();
        var root = JsonNode.Parse(await response.Content.ReadAsStringAsync(cancellationToken)) as JsonObject;
        var properties = root?["properties"] as JsonObject;
        var columns = properties?["columns"] as JsonArray ?? [];
        var row = (properties?["rows"] as JsonArray)?.FirstOrDefault() as JsonArray;
        double? cost = null;
        string? currency = null;
        if (row is not null)
        {
            for (var index = 0; index < columns.Count && index < row.Count; index++)
            {
                var name = columns[index]?["name"]?.ToString();
                if (string.Equals(name, "PreTaxCost", StringComparison.OrdinalIgnoreCase)) cost = Number(row[index]);
                if (string.Equals(name, "Currency", StringComparison.OrdinalIgnoreCase)) currency = row[index]?.ToString();
            }
        }
        return new JsonObject
        {
            ["available"] = true,
            ["period"] = "month_to_date",
            ["actual_cost"] = cost,
            ["currency"] = currency ?? "BRL"
        };
    }

    private static double? Number(JsonNode? node) =>
        double.TryParse(node?.ToString(), System.Globalization.NumberStyles.Any, System.Globalization.CultureInfo.InvariantCulture, out var value)
            ? value
            : null;

    private static string? ParseSubscriptionId(string? ownerName)
    {
        if (string.IsNullOrWhiteSpace(ownerName)) return null;
        var value = ownerName.Split('+', 2)[0].Trim();
        return Guid.TryParse(value, out _) ? value : null;
    }

    private static string ToSnakeCase(string value) =>
        string.Concat(value.Select((character, index) => char.IsUpper(character) && index > 0
            ? $"_{char.ToLowerInvariant(character)}"
            : char.ToLowerInvariant(character).ToString()));
}
