using Gabiru.Api.Services;

var tempRoot = Path.Combine(
    Path.GetTempPath(),
    $"gabiru-image-cleanup-{Guid.NewGuid():N}");
Directory.CreateDirectory(tempRoot);

try
{
    var productsDirectory = Path.Combine(tempRoot, "products");
    Directory.CreateDirectory(productsDirectory);

    var ownedImage = Path.Combine(productsDirectory, "owned.png");
    await File.WriteAllTextAsync(ownedImage, "owned");
    Assert(
        LocalUploadStorage.TryDelete(
            "https://mongoloide.azurewebsites.net/uploads/products/owned.png?cache=1",
            "mongoloide.azurewebsites.net",
            tempRoot),
        "A imagem local deveria ser removida.");
    Assert(!File.Exists(ownedImage), "O arquivo local ainda existe.");

    var externalImage = Path.Combine(productsDirectory, "external.png");
    await File.WriteAllTextAsync(externalImage, "external");
    Assert(
        !LocalUploadStorage.TryDelete(
            "https://example.com/uploads/products/external.png",
            "mongoloide.azurewebsites.net",
            tempRoot),
        "Uma imagem externa não pode ser removida.");
    Assert(File.Exists(externalImage), "O arquivo associado à URL externa foi removido.");

    Assert(
        !LocalUploadStorage.TryResolvePath(
            "/uploads/../outside.png",
            "mongoloide.azurewebsites.net",
            tempRoot,
            out _),
        "Um caminho fora da pasta de uploads não pode ser aceito.");

    var relativeImage = Path.Combine(productsDirectory, "relative.png");
    await File.WriteAllTextAsync(relativeImage, "relative");
    Assert(
        LocalUploadStorage.TryDelete(
            "/uploads/products/relative.png",
            "mongoloide.azurewebsites.net",
            tempRoot),
        "Uma URL local relativa deveria ser removida.");

    var contentRoot = Path.Combine(tempRoot, "site", "wwwroot");
    var legacyData = Path.Combine(contentRoot, "App_Data");
    var legacyImage = Path.Combine(legacyData, "uploads", "products", "legacy.png");
    var legacyApk = Path.Combine(legacyData, "updates", "GabiruSystem.apk");
    Directory.CreateDirectory(Path.GetDirectoryName(legacyImage)!);
    Directory.CreateDirectory(Path.GetDirectoryName(legacyApk)!);
    await File.WriteAllTextAsync(legacyImage, "legacy-image");
    await File.WriteAllTextAsync(legacyApk, "legacy-apk");

    var azureHome = Path.Combine(tempRoot, "azure-home");
    var persistentData = PersistentDataStorage.ResolveDataDirectory(
        contentRoot,
        configuredPath: null,
        azureHome,
        isAzureAppService: true);
    Assert(
        persistentData == Path.GetFullPath(Path.Combine(azureHome, "data", "GabiruSystem")),
        "A Azure deveria usar uma pasta persistente fora de site/wwwroot.");
    Assert(
        PersistentDataStorage.CopyMissingFiles(legacyData, persistentData) == 2,
        "Os arquivos legados deveriam ser migrados uma única vez.");
    Assert(
        File.Exists(Path.Combine(persistentData, "uploads", "products", "legacy.png")),
        "A imagem legada não foi preservada.");
    Assert(
        File.Exists(Path.Combine(persistentData, "updates", "GabiruSystem.apk")),
        "O APK legado não foi preservado.");
    Assert(
        PersistentDataStorage.CopyMissingFiles(legacyData, persistentData) == 0,
        "A migração não deve sobrescrever arquivos já preservados.");

    var localData = PersistentDataStorage.ResolveDataDirectory(
        contentRoot,
        configuredPath: null,
        azureHomePath: null,
        isAzureAppService: false);
    Assert(
        localData == Path.GetFullPath(legacyData),
        "O desenvolvimento local deve continuar usando App_Data.");

    Console.WriteLine("Verificação de armazenamento e limpeza de imagens concluída com sucesso.");
}
finally
{
    var expectedPrefix = Path.Combine(Path.GetTempPath(), "gabiru-image-cleanup-");
    if (tempRoot.StartsWith(expectedPrefix, StringComparison.OrdinalIgnoreCase) && Directory.Exists(tempRoot))
        Directory.Delete(tempRoot, recursive: true);
}

static void Assert(bool condition, string message)
{
    if (!condition) throw new InvalidOperationException(message);
}
