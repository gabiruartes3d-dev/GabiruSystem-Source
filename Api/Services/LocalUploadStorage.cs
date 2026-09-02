using System.Security.Cryptography;
using System.Text;

namespace Gabiru.Api.Services;

public static class LocalUploadStorage
{
    private const string UploadPathPrefix = "/uploads/";

    public static string CompanySubdirectory(string companyId)
    {
        var hash = SHA256.HashData(Encoding.UTF8.GetBytes(companyId));
        return Path.Combine("companies", Convert.ToHexString(hash).ToLowerInvariant());
    }

    public static string CompanyDirectory(string companyId, string uploadsDirectory)
    {
        var root = Path.GetFullPath(uploadsDirectory)
            .TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        return Path.GetFullPath(Path.Combine(root, CompanySubdirectory(companyId)));
    }

    public static bool TryDelete(
        string? fileUrl,
        string requestHost,
        string uploadsDirectory)
    {
        if (!TryResolvePath(fileUrl, requestHost, uploadsDirectory, out var filePath))
            return false;
        if (!File.Exists(filePath)) return false;

        File.Delete(filePath);
        return true;
    }

    public static bool TryDeleteForCompany(
        string? fileUrl,
        string requestHost,
        string uploadsDirectory,
        string companyId)
    {
        if (!TryResolvePath(fileUrl, requestHost, uploadsDirectory, out var filePath) ||
            !BelongsToCompany(filePath, companyId, uploadsDirectory) ||
            !File.Exists(filePath))
            return false;

        File.Delete(filePath);
        return true;
    }

    public static bool BelongsToCompany(string filePath, string companyId, string uploadsDirectory)
    {
        var companyDirectory = CompanyDirectory(companyId, uploadsDirectory)
            .TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        var comparison = OperatingSystem.IsWindows()
            ? StringComparison.OrdinalIgnoreCase
            : StringComparison.Ordinal;
        return filePath.StartsWith(companyDirectory + Path.DirectorySeparatorChar, comparison);
    }

    public static bool TryResolvePath(
        string? fileUrl,
        string requestHost,
        string uploadsDirectory,
        out string filePath)
    {
        filePath = string.Empty;
        if (string.IsNullOrWhiteSpace(fileUrl) || string.IsNullOrWhiteSpace(requestHost))
            return false;

        string urlPath;
        if (Uri.TryCreate(fileUrl, UriKind.Absolute, out var absolute))
        {
            if (!string.Equals(absolute.Host, requestHost, StringComparison.OrdinalIgnoreCase))
                return false;
            urlPath = absolute.AbsolutePath;
        }
        else
        {
            urlPath = fileUrl.Split('?', '#')[0];
        }

        if (!urlPath.StartsWith(UploadPathPrefix, StringComparison.OrdinalIgnoreCase))
            return false;

        string relativePath;
        try
        {
            relativePath = Uri.UnescapeDataString(urlPath[UploadPathPrefix.Length..])
                .Replace('/', Path.DirectorySeparatorChar);
        }
        catch (UriFormatException)
        {
            return false;
        }

        if (string.IsNullOrWhiteSpace(relativePath) || Path.IsPathRooted(relativePath))
            return false;

        var root = Path.GetFullPath(uploadsDirectory)
            .TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        var candidate = Path.GetFullPath(Path.Combine(root, relativePath));
        var comparison = OperatingSystem.IsWindows()
            ? StringComparison.OrdinalIgnoreCase
            : StringComparison.Ordinal;
        var rootPrefix = root + Path.DirectorySeparatorChar;
        if (!candidate.StartsWith(rootPrefix, comparison)) return false;

        filePath = candidate;
        return true;
    }
}
