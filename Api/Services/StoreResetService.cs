using System.Net;
using System.Net.Http.Headers;
using System.Text.Json;
using System.Text.Json.Nodes;
using Gabiru.Api.Data;
using Gabiru.Api.Models;
using MongoDB.Driver;

namespace Gabiru.Api.Services;

public sealed class StoreResetService(
    MongoDbContext db,
    IHttpClientFactory httpClientFactory,
    IConfiguration configuration,
    AsaasService asaas,
    ILogger<StoreResetService> logger)
{
    public async Task<SaasCompanyDeletionResult?> DeleteCompanyAsync(
        string companyId,
        AppUser user,
        string requestHost,
        string uploadsDirectory,
        CancellationToken cancellationToken)
    {
        if (!user.DonoDoSaas)
            throw new UnauthorizedAccessException("Apenas o dono do SaaS pode excluir empresas.");
        if (string.Equals(companyId, user.CompanyId, StringComparison.Ordinal))
            throw new InvalidOperationException("A empresa do dono do SaaS não pode ser excluída por este painel.");

        var records = await db.EntityRecords
            .Find(x => x.CompanyId == companyId)
            .ToListAsync(cancellationToken);
        var company = records.FirstOrDefault(x =>
            x.EntityName == "Company" &&
            x.Id == companyId &&
            x.DeletedAt == null);
        if (company is null) return null;

        var companyUsers = await db.Users
            .Find(x => x.CompanyId == companyId)
            .ToListAsync(cancellationToken);
        if (companyUsers.Any(candidate => candidate.DonoDoSaas))
            throw new InvalidOperationException("Uma conta proprietária do SaaS não pode ser removida.");

        // A exclusão local não pode deixar uma recorrência financeira ativa.
        // Cancela primeiro no provedor; se ele recusar, preserva todos os
        // dados para que o administrador possa tentar novamente com segurança.
        if (asaas.IsConfigured)
        {
            var providerPayments = await db.SaasPayments
                .Find(x => x.CompanyId == companyId)
                .ToListAsync(cancellationToken);
            foreach (var subscriptionId in providerPayments
                         .Select(x => x.ProviderSubscriptionId)
                         .Where(x => !string.IsNullOrWhiteSpace(x))
                         .Distinct(StringComparer.Ordinal))
            {
                var subscription = await asaas.GetSubscriptionAsync(subscriptionId!, cancellationToken);
                if (subscription.Status == "ACTIVE")
                    await asaas.CancelSubscriptionAsync(subscriptionId!, cancellationToken);
            }
            foreach (var paymentId in providerPayments
                         .Where(x => x.Status == "PENDING" && string.IsNullOrWhiteSpace(x.ProviderSubscriptionId))
                         .Select(x => x.ProviderPaymentId)
                         .Where(x => !string.IsNullOrWhiteSpace(x))
                         .Distinct(StringComparer.Ordinal))
            {
                await asaas.CancelPaymentAsync(paymentId!, cancellationToken);
            }
        }

        return await DeleteCompanyDataAsync(
            companyId,
            records,
            companyUsers,
            requestHost,
            uploadsDirectory,
            cancellationToken);
    }

    public async Task<bool> TryCleanupLegacyDeletedCompanyForEmailAsync(
        string email,
        string requestHost,
        string uploadsDirectory,
        CancellationToken cancellationToken)
    {
        var existingUser = await db.Users
            .Find(x => x.Email == email)
            .FirstOrDefaultAsync(cancellationToken);
        if (existingUser is null ||
            !existingUser.Disabled ||
            existingUser.DonoDoSaas ||
            string.IsNullOrWhiteSpace(existingUser.CompanyId))
        {
            return false;
        }

        var companyId = existingUser.CompanyId;
        var activeCompanyExists = await db.EntityRecords
            .Find(x =>
                x.EntityName == "Company" &&
                x.Id == companyId &&
                x.DeletedAt == null)
            .AnyAsync(cancellationToken);
        if (activeCompanyExists) return false;

        var companyUsers = await db.Users
            .Find(x => x.CompanyId == companyId)
            .ToListAsync(cancellationToken);
        if (companyUsers.Count == 0 ||
            companyUsers.Any(candidate => candidate.DonoDoSaas || !candidate.Disabled))
        {
            return false;
        }

        var records = await db.EntityRecords
            .Find(x => x.CompanyId == companyId)
            .ToListAsync(cancellationToken);
        var result = await DeleteCompanyDataAsync(
            companyId,
            records,
            companyUsers,
            requestHost,
            uploadsDirectory,
            cancellationToken);
        logger.LogWarning(
            "A limpeza pendente da empresa excluída {CompanyId} foi concluída ao liberar o e-mail {Email}: {DeletedRecords} registros e {DeletedUsers} usuários removidos.",
            companyId,
            email,
            result.DeletedRecords,
            result.DeletedUsers);
        return true;
    }

    private async Task<SaasCompanyDeletionResult> DeleteCompanyDataAsync(
        string companyId,
        IReadOnlyCollection<EntityRecord> records,
        IReadOnlyCollection<AppUser> companyUsers,
        string requestHost,
        string uploadsDirectory,
        CancellationToken cancellationToken)
    {

        var candidateFiles = ResolveUploadPaths(
            records,
            requestHost,
            uploadsDirectory);
        var otherActiveRecords = await db.EntityRecords
            .Find(x => x.CompanyId != companyId && x.DeletedAt == null)
            .ToListAsync(cancellationToken);
        var sharedFiles = ResolveUploadPaths(
            otherActiveRecords,
            requestHost,
            uploadsDirectory);
        var userIds = companyUsers.Select(candidate => candidate.Id).ToList();

        long deletedRecords;
        long deletedUsers;
        long revokedSessions = 0;
        long deletedVerificationCodes = 0;
        long deletedPasswordResetTokens = 0;
        using (var session = await db.StartSessionAsync(cancellationToken))
        {
            session.StartTransaction();
            try
            {
                var recordsResult = await db.EntityRecords.DeleteManyAsync(
                    session,
                    x => x.CompanyId == companyId,
                    cancellationToken: cancellationToken);
                await db.SaasPayments.DeleteManyAsync(
                    session,
                    x => x.CompanyId == companyId,
                    cancellationToken: cancellationToken);

                if (userIds.Count > 0)
                {
                    var userFilter = Builders<AuthSession>.Filter.In(x => x.UserId, userIds);
                    var sessionsResult = await db.Sessions.DeleteManyAsync(
                        session,
                        userFilter,
                        cancellationToken: cancellationToken);
                    var verificationResult = await db.VerificationCodes.DeleteManyAsync(
                        session,
                        Builders<VerificationCode>.Filter.In(x => x.UserId, userIds),
                        cancellationToken: cancellationToken);
                    var passwordResetResult = await db.PasswordResetTokens.DeleteManyAsync(
                        session,
                        Builders<PasswordResetToken>.Filter.In(x => x.UserId, userIds),
                        cancellationToken: cancellationToken);
                    revokedSessions = sessionsResult.DeletedCount;
                    deletedVerificationCodes = verificationResult.DeletedCount;
                    deletedPasswordResetTokens = passwordResetResult.DeletedCount;
                }

                var usersResult = await db.Users.DeleteManyAsync(
                    session,
                    x => x.CompanyId == companyId,
                    cancellationToken: cancellationToken);
                deletedRecords = recordsResult.DeletedCount;
                deletedUsers = usersResult.DeletedCount;
                await session.CommitTransactionAsync(cancellationToken);
            }
            catch
            {
                if (session.IsInTransaction)
                    await session.AbortTransactionAsync(cancellationToken);
                throw;
            }
        }

        var fileResult = DeleteStoreFiles(
            companyId,
            candidateFiles,
            sharedFiles,
            uploadsDirectory);
        var oneDriveResult = await DeleteOneDriveFolderAsync(
            companyId,
            cancellationToken);
        if (fileResult.FailedFiles > 0 || oneDriveResult.FailedFolders > 0)
        {
            logger.LogWarning(
                "A empresa {CompanyId} foi excluída, mas {FailedFiles} arquivo(s) local(is) e {FailedFolders} pasta(s) remota(s) não puderam ser removidos.",
                companyId,
                fileResult.FailedFiles,
                oneDriveResult.FailedFolders);
        }

        return new SaasCompanyDeletionResult(
            companyId,
            deletedRecords,
            deletedUsers,
            revokedSessions,
            deletedVerificationCodes,
            deletedPasswordResetTokens,
            fileResult.DeletedFiles,
            fileResult.SharedFiles,
            fileResult.FailedFiles,
            oneDriveResult.DeletedFolders,
            oneDriveResult.FailedFolders);
    }

    public async Task<StoreResetResult?> FormatAsync(
        string companyId,
        AppUser user,
        string requestHost,
        string uploadsDirectory,
        CancellationToken cancellationToken)
    {
        if (!string.Equals(user.CompanyId, companyId, StringComparison.Ordinal))
            throw new UnauthorizedAccessException("A loja informada não pertence ao usuário autenticado.");

        var records = await db.EntityRecords
            .Find(x => x.CompanyId == companyId)
            .ToListAsync(cancellationToken);
        var company = records.FirstOrDefault(x =>
            x.EntityName == "Company" &&
            x.Id == companyId &&
            x.DeletedAt == null);
        if (company is null) return null;

        if (!user.DonoDoSaas &&
            !string.Equals(company.CreatedById, user.Id, StringComparison.Ordinal))
        {
            throw new UnauthorizedAccessException(
                "Somente o responsável que criou a loja pode formatar o sistema.");
        }

        var candidateFiles = ResolveUploadPaths(
            records,
            requestHost,
            uploadsDirectory);
        var otherActiveRecords = await db.EntityRecords
            .Find(x => x.CompanyId != companyId && x.DeletedAt == null)
            .ToListAsync(cancellationToken);
        var sharedFiles = ResolveUploadPaths(
            otherActiveRecords,
            requestHost,
            uploadsDirectory);

        long deletedRecords;
        long detachedUsers;
        using (var session = await db.StartSessionAsync(cancellationToken))
        {
            session.StartTransaction();
            try
            {
                var recordsResult = await db.EntityRecords.DeleteManyAsync(
                    session,
                    x => x.CompanyId == companyId,
                    cancellationToken: cancellationToken);
                var usersResult = await db.Users.UpdateManyAsync(
                    session,
                    x => x.CompanyId == companyId,
                    Builders<AppUser>.Update
                        .Unset(x => x.CompanyId)
                        .Set(x => x.UpdatedDate, DateTime.UtcNow),
                    cancellationToken: cancellationToken);
                deletedRecords = recordsResult.DeletedCount;
                detachedUsers = usersResult.ModifiedCount;
                await session.CommitTransactionAsync(cancellationToken);
            }
            catch
            {
                if (session.IsInTransaction)
                    await session.AbortTransactionAsync(cancellationToken);
                throw;
            }
        }

        var fileResult = DeleteStoreFiles(
            companyId,
            candidateFiles,
            sharedFiles,
            uploadsDirectory);
        var oneDriveResult = await DeleteOneDriveFolderAsync(
            companyId,
            cancellationToken);
        if (fileResult.FailedFiles > 0)
        {
            logger.LogWarning(
                "A loja {CompanyId} foi formatada, mas {FailedFiles} arquivo(s) local(is) não puderam ser removidos.",
                companyId,
                fileResult.FailedFiles);
        }

        return new StoreResetResult(
            companyId,
            deletedRecords,
            detachedUsers,
            fileResult.DeletedFiles,
            fileResult.SharedFiles,
            fileResult.FailedFiles,
            oneDriveResult.DeletedFolders,
            oneDriveResult.FailedFolders);
    }

    private async Task<RemoteCleanupResult> DeleteOneDriveFolderAsync(
        string companyId,
        CancellationToken cancellationToken)
    {
        var accessToken = configuration["OneDrive:AccessToken"];
        if (string.IsNullOrWhiteSpace(accessToken))
            return new RemoteCleanupResult(0, 0);

        var companyFolder = Path.GetFileName(
            LocalUploadStorage.CompanySubdirectory(companyId));
        var requestUrl =
            $"https://graph.microsoft.com/v1.0/me/drive/root:/GabiruSystem/companies/{companyFolder}";
        try
        {
            using var request = new HttpRequestMessage(HttpMethod.Delete, requestUrl);
            request.Headers.Authorization =
                new AuthenticationHeaderValue("Bearer", accessToken);
            using var response = await httpClientFactory
                .CreateClient()
                .SendAsync(request, cancellationToken);
            if (response.IsSuccessStatusCode)
                return new RemoteCleanupResult(1, 0);
            if (response.StatusCode == HttpStatusCode.NotFound)
                return new RemoteCleanupResult(0, 0);

            logger.LogWarning(
                "O OneDrive recusou a exclusão da pasta da loja {CompanyId} ({StatusCode}).",
                companyId,
                (int)response.StatusCode);
            return new RemoteCleanupResult(0, 1);
        }
        catch (Exception exception) when (
            exception is HttpRequestException or TaskCanceledException)
        {
            logger.LogWarning(
                exception,
                "Não foi possível excluir a pasta da loja {CompanyId} no OneDrive.",
                companyId);
            return new RemoteCleanupResult(0, 1);
        }
    }

    private static HashSet<string> ResolveUploadPaths(
        IEnumerable<EntityRecord> records,
        string requestHost,
        string uploadsDirectory)
    {
        var result = new HashSet<string>(PathComparer);
        foreach (var record in records)
        {
            try
            {
                CollectUploadPaths(
                    JsonNode.Parse(record.DataJson),
                    requestHost,
                    uploadsDirectory,
                    result);
            }
            catch (JsonException)
            {
                // Um registro inválido não impede a remoção dos demais dados.
            }
        }
        return result;
    }

    private static void CollectUploadPaths(
        JsonNode? node,
        string requestHost,
        string uploadsDirectory,
        ISet<string> result)
    {
        switch (node)
        {
            case JsonValue value when value.TryGetValue<string>(out var text):
                if (LocalUploadStorage.TryResolvePath(
                    text,
                    requestHost,
                    uploadsDirectory,
                    out var filePath))
                {
                    result.Add(filePath);
                }
                break;
            case JsonObject objectNode:
                foreach (var item in objectNode)
                    CollectUploadPaths(item.Value, requestHost, uploadsDirectory, result);
                break;
            case JsonArray arrayNode:
                foreach (var item in arrayNode)
                    CollectUploadPaths(item, requestHost, uploadsDirectory, result);
                break;
        }
    }

    private static FileCleanupResult DeleteStoreFiles(
        string companyId,
        HashSet<string> candidateFiles,
        HashSet<string> sharedFiles,
        string uploadsDirectory)
    {
        var companyDirectory = LocalUploadStorage.CompanyDirectory(
            companyId,
            uploadsDirectory);
        if (Directory.Exists(companyDirectory))
        {
            foreach (var file in Directory.EnumerateFiles(
                companyDirectory,
                "*",
                SearchOption.AllDirectories))
            {
                candidateFiles.Add(Path.GetFullPath(file));
            }
        }

        long deleted = 0;
        long shared = 0;
        long failed = 0;
        foreach (var filePath in candidateFiles)
        {
            var companyOwned = IsInside(filePath, companyDirectory);
            if (!companyOwned && sharedFiles.Contains(filePath))
            {
                shared++;
                continue;
            }
            if (!File.Exists(filePath)) continue;
            try
            {
                File.Delete(filePath);
                deleted++;
            }
            catch (Exception exception) when (
                exception is IOException or UnauthorizedAccessException)
            {
                failed++;
            }
        }

        if (Directory.Exists(companyDirectory))
        {
            foreach (var directory in Directory
                .EnumerateDirectories(companyDirectory, "*", SearchOption.AllDirectories)
                .OrderByDescending(path => path.Length))
            {
                try { Directory.Delete(directory, recursive: false); }
                catch (Exception exception) when (
                    exception is IOException or UnauthorizedAccessException) { }
            }
            try { Directory.Delete(companyDirectory, recursive: false); }
            catch (Exception exception) when (
                exception is IOException or UnauthorizedAccessException) { }
        }

        return new FileCleanupResult(deleted, shared, failed);
    }

    private static bool IsInside(string filePath, string directory)
    {
        var root = Path.GetFullPath(directory)
            .TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar) +
            Path.DirectorySeparatorChar;
        return Path.GetFullPath(filePath).StartsWith(root, PathComparison);
    }

    private static StringComparer PathComparer => OperatingSystem.IsWindows()
        ? StringComparer.OrdinalIgnoreCase
        : StringComparer.Ordinal;

    private static StringComparison PathComparison => OperatingSystem.IsWindows()
        ? StringComparison.OrdinalIgnoreCase
        : StringComparison.Ordinal;

    private sealed record FileCleanupResult(
        long DeletedFiles,
        long SharedFiles,
        long FailedFiles);

    private sealed record RemoteCleanupResult(
        long DeletedFolders,
        long FailedFolders);
}

public sealed record StoreResetResult(
    string CompanyId,
    long DeletedRecords,
    long DetachedUsers,
    long DeletedFiles,
    long SharedFiles,
    long FailedFiles,
    long DeletedRemoteFolders,
    long FailedRemoteFolders);

public sealed record SaasCompanyDeletionResult(
    string CompanyId,
    long DeletedRecords,
    long DeletedUsers,
    long RevokedSessions,
    long DeletedVerificationCodes,
    long DeletedPasswordResetTokens,
    long DeletedFiles,
    long SharedFiles,
    long FailedFiles,
    long DeletedRemoteFolders,
    long FailedRemoteFolders);
