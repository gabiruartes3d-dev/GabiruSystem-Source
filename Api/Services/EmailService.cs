using System.Net;
using System.Net.Mail;

namespace Gabiru.Api.Services;

public sealed class EmailService(IConfiguration configuration, ILogger<EmailService> logger, IHostEnvironment environment)
{
    public async Task<bool> SendVerificationCodeAsync(string email, string code, CancellationToken cancellationToken)
    {
        var subject = "Código de verificação - GabiruSystem";
        var body = $"Seu código de verificação é: <strong>{WebUtility.HtmlEncode(code)}</strong>. Ele expira em 15 minutos.";
        return await SendAsync(email, subject, body, $"OTP de desenvolvimento para {email}: {code}", cancellationToken);
    }

    public async Task<bool> SendPasswordResetAsync(string email, string token, CancellationToken cancellationToken)
    {
        var frontendBaseUrl = configuration["Frontend:BaseUrl"]?.TrimEnd('/') ?? "http://localhost:5173";
        var link = $"{frontendBaseUrl}/reset-password?token={Uri.EscapeDataString(token)}";
        var subject = "Redefinição de senha - GabiruSystem";
        var body = $"Use este link para redefinir sua senha: <a href=\"{WebUtility.HtmlEncode(link)}\">redefinir senha</a>. O link expira em 30 minutos.";
        return await SendAsync(email, subject, body, $"Link de redefinição para {email}: {link}", cancellationToken);
    }

    private async Task<bool> SendAsync(
        string recipient,
        string subject,
        string htmlBody,
        string developmentMessage,
        CancellationToken cancellationToken)
    {
        var host = configuration["Smtp:Host"];
        var from = configuration["Smtp:From"];

        if (string.IsNullOrWhiteSpace(host) || string.IsNullOrWhiteSpace(from))
        {
            if (environment.IsDevelopment()) logger.LogWarning("{DevelopmentMessage}", developmentMessage);
            return false;
        }

        using var message = new MailMessage(from, recipient, subject, htmlBody) { IsBodyHtml = true };
        using var client = new SmtpClient(host, configuration.GetValue("Smtp:Port", 587))
        {
            EnableSsl = configuration.GetValue("Smtp:EnableSsl", true)
        };

        var username = configuration["Smtp:Username"];
        var password = configuration["Smtp:Password"];
        if (!string.IsNullOrWhiteSpace(username)) client.Credentials = new NetworkCredential(username, password);

        await client.SendMailAsync(message, cancellationToken);
        return true;
    }
}
