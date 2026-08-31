# Segurança

Este repositório não deve armazenar credenciais, tokens, strings de conexão,
perfis de publicação ou chaves de assinatura Android.

## Configuração segura

- Desenvolvimento .NET: use `dotnet user-secrets`.
- Azure: use variáveis de ambiente ou um cofre de segredos.
- Flutter: passe configurações públicas por `--dart-define`.
- Assinatura Android: mantenha o arquivo JKS e suas senhas fora do Git.

Nunca envie valores reais em `appsettings*.json`, `.env`, arquivos de perfil de
publicação ou scripts versionados. Se um segredo for enviado acidentalmente,
revogue-o imediatamente e remova-o também do histórico do Git.

O fluxo automático executa `python Tools/check_secrets.py` em todo push e pull
request para bloquear padrões comuns de tokens, chaves e credenciais.

## Relato de vulnerabilidades

Relate vulnerabilidades de forma privada ao proprietário do repositório. Não
abra uma issue pública contendo detalhes exploráveis ou credenciais.
