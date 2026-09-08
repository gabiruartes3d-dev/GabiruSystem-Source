using Gabiru.Api.Models;
using MongoDB.Bson;
using MongoDB.Driver;

namespace Gabiru.Api.Data;

public sealed class MongoDbContext
{
    private readonly IMongoDatabase database;

    public MongoDbContext(IConfiguration configuration)
    {
        var connectionString = configuration.GetConnectionString("MongoDb");
        if (string.IsNullOrWhiteSpace(connectionString))
        {
            throw new InvalidOperationException(
                "A conexão MongoDB não foi configurada. Defina ConnectionStrings:MongoDb em user-secrets ou variável de ambiente.");
        }

        var databaseName = configuration["MongoDb:DatabaseName"]?.Trim();
        if (string.IsNullOrWhiteSpace(databaseName)) databaseName = "gabiru_system";

        var timeoutSeconds = Math.Clamp(
            configuration.GetValue<int?>("MongoDb:ServerSelectionTimeoutSeconds") ?? 15,
            5,
            120);
        var clientSettings = MongoClientSettings.FromConnectionString(connectionString);
        clientSettings.ServerSelectionTimeout = TimeSpan.FromSeconds(timeoutSeconds);
        clientSettings.ConnectTimeout = TimeSpan.FromSeconds(Math.Min(timeoutSeconds, 15));
        var client = new MongoClient(clientSettings);
        database = client.GetDatabase(databaseName);
    }

    public IMongoCollection<AppUser> Users => database.GetCollection<AppUser>("users");
    public IMongoCollection<AuthSession> Sessions => database.GetCollection<AuthSession>("sessions");
    public IMongoCollection<VerificationCode> VerificationCodes => database.GetCollection<VerificationCode>("verification_codes");
    public IMongoCollection<PasswordResetToken> PasswordResetTokens => database.GetCollection<PasswordResetToken>("password_reset_tokens");
    public IMongoCollection<OAuthState> OAuthStates => database.GetCollection<OAuthState>("oauth_states");
    public IMongoCollection<OAuthCompletion> OAuthCompletions => database.GetCollection<OAuthCompletion>("oauth_completions");
    public IMongoCollection<SaasPayment> SaasPayments => database.GetCollection<SaasPayment>("saas_payments");
    public IMongoCollection<EntityRecord> EntityRecords => database.GetCollection<EntityRecord>("entity_records");
    public IMongoCollection<SystemMigration> SystemMigrations => database.GetCollection<SystemMigration>("system_migrations");

    // Extensões isoladas mantêm seus documentos fora de entity_records.
    public IMongoCollection<T> ModuleCollection<T>(string name) => database.GetCollection<T>(name);

    public Task<IClientSessionHandle> StartSessionAsync(
        CancellationToken cancellationToken = default) =>
        database.Client.StartSessionAsync(cancellationToken: cancellationToken);

    public async Task InitializeAsync(CancellationToken cancellationToken = default)
    {
        await database.RunCommandAsync<BsonDocument>(new BsonDocument("ping", 1), cancellationToken: cancellationToken);

        await Users.Indexes.CreateManyAsync(
        [
            new CreateIndexModel<AppUser>(
                Builders<AppUser>.IndexKeys.Ascending(x => x.Email),
                new CreateIndexOptions { Unique = true, Name = "ux_users_email" }),
            new CreateIndexModel<AppUser>(
                Builders<AppUser>.IndexKeys.Ascending(x => x.GoogleSubject),
                new CreateIndexOptions { Unique = true, Sparse = true, Name = "ux_users_google_subject" })
        ], cancellationToken);

        await Sessions.Indexes.CreateManyAsync(
        [
            new CreateIndexModel<AuthSession>(
                Builders<AuthSession>.IndexKeys.Ascending(x => x.TokenHash),
                new CreateIndexOptions { Unique = true, Name = "ux_sessions_token_hash" }),
            new CreateIndexModel<AuthSession>(
                Builders<AuthSession>.IndexKeys.Ascending(x => x.UserId),
                new CreateIndexOptions { Name = "ix_sessions_user_id" }),
            new CreateIndexModel<AuthSession>(
                Builders<AuthSession>.IndexKeys.Ascending(x => x.ExpiresAt),
                new CreateIndexOptions { ExpireAfter = TimeSpan.Zero, Name = "ttl_sessions_expires_at" })
        ], cancellationToken);

        await VerificationCodes.Indexes.CreateManyAsync(
        [
            new CreateIndexModel<VerificationCode>(
                Builders<VerificationCode>.IndexKeys.Ascending(x => x.UserId),
                new CreateIndexOptions { Name = "ix_verification_codes_user_id" }),
            new CreateIndexModel<VerificationCode>(
                Builders<VerificationCode>.IndexKeys
                    .Ascending(x => x.UserId)
                    .Ascending(x => x.CodeHash)
                    .Ascending(x => x.UsedAt)
                    .Descending(x => x.ExpiresAt),
                new CreateIndexOptions { Name = "ix_verification_codes_lookup" }),
            new CreateIndexModel<VerificationCode>(
                Builders<VerificationCode>.IndexKeys.Ascending(x => x.ExpiresAt),
                new CreateIndexOptions { ExpireAfter = TimeSpan.Zero, Name = "ttl_verification_codes_expires_at" })
        ], cancellationToken);

        await PasswordResetTokens.Indexes.CreateManyAsync(
        [
            new CreateIndexModel<PasswordResetToken>(
                Builders<PasswordResetToken>.IndexKeys.Ascending(x => x.TokenHash),
                new CreateIndexOptions { Unique = true, Name = "ux_password_reset_token_hash" }),
            new CreateIndexModel<PasswordResetToken>(
                Builders<PasswordResetToken>.IndexKeys.Ascending(x => x.ExpiresAt),
                new CreateIndexOptions { ExpireAfter = TimeSpan.Zero, Name = "ttl_password_reset_expires_at" })
        ], cancellationToken);

        await OAuthStates.Indexes.CreateManyAsync(
        [
            new CreateIndexModel<OAuthState>(
                Builders<OAuthState>.IndexKeys.Ascending(x => x.StateHash),
                new CreateIndexOptions { Unique = true, Name = "ux_oauth_state_hash" }),
            new CreateIndexModel<OAuthState>(
                Builders<OAuthState>.IndexKeys.Ascending(x => x.ExpiresAt),
                new CreateIndexOptions { ExpireAfter = TimeSpan.Zero, Name = "ttl_oauth_state_expires_at" })
        ], cancellationToken);

        await OAuthCompletions.Indexes.CreateManyAsync(
        [
            new CreateIndexModel<OAuthCompletion>(
                Builders<OAuthCompletion>.IndexKeys.Ascending(x => x.TicketHash),
                new CreateIndexOptions { Unique = true, Name = "ux_oauth_completion_ticket_hash" }),
            new CreateIndexModel<OAuthCompletion>(
                Builders<OAuthCompletion>.IndexKeys.Ascending(x => x.ExpiresAt),
                new CreateIndexOptions { ExpireAfter = TimeSpan.Zero, Name = "ttl_oauth_completion_expires_at" })
        ], cancellationToken);

        await SaasPayments.Indexes.CreateManyAsync(
        [
            new CreateIndexModel<SaasPayment>(
                Builders<SaasPayment>.IndexKeys.Ascending(x => x.ProviderPaymentId),
                new CreateIndexOptions { Unique = true, Sparse = true, Name = "ux_saas_payments_provider_id" }),
            new CreateIndexModel<SaasPayment>(
                Builders<SaasPayment>.IndexKeys.Ascending(x => x.ProviderSubscriptionId),
                new CreateIndexOptions { Sparse = true, Name = "ix_saas_payments_provider_subscription_id" }),
            new CreateIndexModel<SaasPayment>(
                Builders<SaasPayment>.IndexKeys.Ascending(x => x.CompanyId).Descending(x => x.CreatedDate),
                new CreateIndexOptions { Name = "ix_saas_payments_company_created" }),
            new CreateIndexModel<SaasPayment>(
                Builders<SaasPayment>.IndexKeys
                    .Ascending(x => x.CompanyId)
                    .Ascending(x => x.Status)
                    .Descending(x => x.CreatedDate),
                new CreateIndexOptions { Name = "ix_saas_payments_company_status_created" }),
            new CreateIndexModel<SaasPayment>(
                Builders<SaasPayment>.IndexKeys.Ascending(x => x.PendingKey),
                new CreateIndexOptions { Unique = true, Sparse = true, Name = "ux_saas_payments_pending_key" }),
            new CreateIndexModel<SaasPayment>(
                Builders<SaasPayment>.IndexKeys.Ascending(x => x.ProcessedWebhookEventId),
                new CreateIndexOptions { Unique = true, Sparse = true, Name = "ux_saas_payments_webhook_event" })
        ], cancellationToken);

        await EntityRecords.Indexes.CreateManyAsync(
        [
            new CreateIndexModel<EntityRecord>(
                Builders<EntityRecord>.IndexKeys.Ascending(x => x.EntityName).Ascending(x => x.CompanyId),
                new CreateIndexOptions { Name = "ix_entities_name_company" }),
            new CreateIndexModel<EntityRecord>(
                Builders<EntityRecord>.IndexKeys.Ascending(x => x.EntityName).Descending(x => x.CreatedDate),
                new CreateIndexOptions { Name = "ix_entities_name_created" }),
            new CreateIndexModel<EntityRecord>(
                Builders<EntityRecord>.IndexKeys.Ascending(x => x.CompanyId).Ascending(x => x.UpdatedDate),
                new CreateIndexOptions { Name = "ix_entities_company_updated" }),
            new CreateIndexModel<EntityRecord>(
                Builders<EntityRecord>.IndexKeys.Ascending(x => x.ClientMutationId),
                new CreateIndexOptions { Name = "ux_entities_client_mutation", Unique = true, Sparse = true })
        ], cancellationToken);

        await ApplySaasOwnerMigrationAsync(cancellationToken);
    }

    private async Task ApplySaasOwnerMigrationAsync(CancellationToken cancellationToken)
    {
        const string migrationId = "2026-08-add-dono-do-saas";
        var alreadyApplied = await SystemMigrations
            .Find(x => x.Id == migrationId)
            .AnyAsync(cancellationToken);
        if (alreadyApplied) return;

        var hasOwner = await Users.Find(x => x.DonoDoSaas).AnyAsync(cancellationToken);
        if (!hasOwner)
        {
            var legacyAdministrator = await Users
                .Find(x => x.Role == "admin")
                .SortBy(x => x.CreatedDate)
                .FirstOrDefaultAsync(cancellationToken);
            if (legacyAdministrator is not null)
            {
                await Users.UpdateOneAsync(
                    x => x.Id == legacyAdministrator.Id,
                    Builders<AppUser>.Update
                        .Set(x => x.DonoDoSaas, true)
                        .Set(x => x.UpdatedDate, DateTime.UtcNow),
                    cancellationToken: cancellationToken);
            }
        }

        await SystemMigrations.InsertOneAsync(
            new SystemMigration { Id = migrationId },
            cancellationToken: cancellationToken);
    }

}
