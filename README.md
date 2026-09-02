# GabiruSystem

Projeto independente composto por:

- `Api/`: ASP.NET Core Minimal API com MongoDB.
- `Frontend/`: aplicativo Flutter para Web, Android, iOS e Windows.
- `Artifacts/`: APKs, pacotes de API e documentos preservados das versões anteriores.
- `Deploy/GitHubPagesRoot/`: repositório ativo de publicação do site.
- `Verification/`: verificações auxiliares da API.
- `Output/`: modelos e arquivos auxiliares gerados.

Esta pasta é a origem oficial do projeto. Não há dependência do frontend ou do backend legado.

## Requisitos

- .NET SDK 10
- Flutter 3.44 ou superior

## Configurar a API

A conexão do MongoDB e as credenciais de serviços devem ser configuradas fora do código. Para desenvolvimento local:

```powershell
dotnet user-secrets set "ConnectionStrings:MongoDb" "mongodb+srv://USUARIO:SENHA@CLUSTER/" --project Api/Gabiru.Api.csproj
dotnet run --project Api/Gabiru.Api.csproj
```

A API local usa `http://localhost:5080`. Em produção, configure `ConnectionStrings__MongoDb` e as demais opções por variáveis de ambiente ou cofre de segredos.

## Cobranças PIX pelo Asaas

O sistema gera cobranças PIX dinâmicas para os planos pagos e atualiza o plano
somente depois da confirmação do webhook. Configure os segredos exclusivamente
no servidor da API (ou Azure App Service), nunca no aplicativo Flutter:

```text
Asaas__ApiKey=$aact_hmlg_ou_$aact_prod_sua_chave
Asaas__WebhookToken=token-aleatorio-com-pelo-menos-32-caracteres
Asaas__Environment=sandbox
```

Para produção, altere `Asaas__Environment` para `production` e utilize a chave
de produção correspondente. No painel do Asaas, crie um webhook para:

```text
https://mongoloide.azurewebsites.net/api/payments/asaas/webhook
```

Configure o mesmo token em “Token de autenticação” e selecione pelo menos os
eventos `PAYMENT_RECEIVED`, `PAYMENT_CONFIRMED`, `PAYMENT_OVERDUE`,
`PAYMENT_DELETED` e `PAYMENT_REFUNDED`.

## Executar o Flutter

```powershell
cd Frontend
flutter pub get
flutter run -d chrome --web-port 5173
```

Para consumir a API local:

```powershell
flutter run -d chrome --web-port 5173 --dart-define=API_URL=http://localhost:5080
```

## Verificações

```powershell
dotnet build Api/Gabiru.Api.csproj
cd Frontend
flutter analyze
flutter test
flutter build web
```

## Publicação Web

Depois de gerar `Frontend/build/web`, copie o conteúdo para
`Deploy/GitHubPagesRoot`, preserve o arquivo `.nojekyll` e publique pelo
repositório Git configurado nessa pasta.
