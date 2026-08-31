namespace Gabiru.Api.Services;

public static class PersistentDataStorage
{
    private const string ApplicationDirectory = "GabiruSystem";

    public static string ResolveDataDirectory(
        string contentRootPath,
        string? configuredPath,
        string? azureHomePath,
        bool isAzureAppService)
    {
        if (string.IsNullOrWhiteSpace(contentRootPath))
            throw new ArgumentException("A pasta raiz da aplicação é obrigatória.", nameof(contentRootPath));

        if (!string.IsNullOrWhiteSpace(configuredPath))
        {
            var expanded = Environment.ExpandEnvironmentVariables(configuredPath.Trim());
            return Path.GetFullPath(
                Path.IsPathRooted(expanded)
                    ? expanded
                    : Path.Combine(contentRootPath, expanded));
        }

        if (isAzureAppService && !string.IsNullOrWhiteSpace(azureHomePath))
        {
            return Path.GetFullPath(
                Path.Combine(azureHomePath.Trim(), "data", ApplicationDirectory));
        }

        return Path.GetFullPath(Path.Combine(contentRootPath, "App_Data"));
    }

    public static int CopyMissingFiles(string sourceDirectory, string targetDirectory)
    {
        var source = Path.GetFullPath(sourceDirectory)
            .TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        var target = Path.GetFullPath(targetDirectory)
            .TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        var comparison = OperatingSystem.IsWindows()
            ? StringComparison.OrdinalIgnoreCase
            : StringComparison.Ordinal;

        if (string.Equals(source, target, comparison) || !Directory.Exists(source))
            return 0;

        var sourceFiles = Directory.EnumerateFiles(source, "*", SearchOption.AllDirectories)
            .ToArray();
        Directory.CreateDirectory(target);

        var copied = 0;
        foreach (var sourceFile in sourceFiles)
        {
            var relativePath = Path.GetRelativePath(source, sourceFile);
            var targetFile = Path.Combine(target, relativePath);
            if (File.Exists(targetFile)) continue;

            var targetParent = Path.GetDirectoryName(targetFile);
            if (!string.IsNullOrWhiteSpace(targetParent))
                Directory.CreateDirectory(targetParent);
            File.Copy(sourceFile, targetFile, overwrite: false);
            copied++;
        }

        return copied;
    }
}
