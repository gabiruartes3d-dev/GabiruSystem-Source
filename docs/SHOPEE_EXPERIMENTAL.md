# Shopee experimental — GabiruSystem

## Escopo e estado desta versão

Módulo opcional, isolado e desligado por padrão. A primeira versão oferece identificação da loja, indicação de credenciais disponíveis, teste manual de conexão, consulta paginada dos produtos internos, rascunhos de publicação e logs. Não publica produtos, não altera produtos internos, não sincroniza estoque/preço/pedidos/vendas e não registra jobs, timers ou serviços em segundo plano.

**“Publicar • preparar” salva somente um rascunho. “Pendente” indica esse rascunho, não uma fila de envio.** Os botões de conectar por OAuth e sincronizar ficam explicitamente indisponíveis. Os contratos dessas operações retornam `not_implemented`, nunca sucesso simulado.

## Arquitetura e pontos de ligação

O projeto usa Flutter com `AppShell` e rotas nomeadas, `ApiClient` com sessão Bearer, ASP.NET Minimal APIs e MongoDB. O módulo reutiliza esses mecanismos:

- `Api/Integrations/ExperimentalModule.cs`: registro condicional de dependências, descoberta de flags, endpoints isolados e filtro de autenticação/empresa.
- `Api/Integrations/Marketplaces/IMarketplaceProvider.cs`: contrato pequeno para conectar, testar, publicar, atualizar produto/estoque e consultar pedidos.
- `Api/Integrations/Shopee/`: modelos, repositório, credenciais, cliente HTTP, provedor e serviço de rascunhos.
- `Frontend/lib/experimental/experimental_registry.dart`: registro das opções e rotas experimentais. Adicionar um futuro provedor aqui não exige alterar módulos de negócio.
- `Frontend/lib/experimental/shopee/`: comunicação, tela com seções e formulário de rascunho.

Pontos alterados no núcleo (somente cinco arquivos):

1. `Api/Program.cs`: import do módulo, `AddExperimentalIntegrations` e `MapExperimentalIntegrations`.
2. `Api/Data/MongoDbContext.cs`: acesso genérico `ModuleCollection<T>`, utilizando a conexão existente.
3. `Api/appsettings.json`: flag com valor `false`.
4. `Frontend/lib/app.dart`: import e inclusão de `experimentalRoutes(controller.api)`.
5. `Frontend/lib/screens/shell/app_shell.dart`: descoberta opcional das opções, grupo no menu, ícone e exclusão do atalho genérico “Novo cadastro” para a integração.

Não há alterações em modelos Product, estoque, vendas, financeiro ou suas collections. A dependência é unidirecional: integração → leitura de `EntityService`. O núcleo não chama serviços Shopee ao salvar/excluir um produto. Categorias, imagens e pedidos externos terão serviços próprios quando suas operações forem implementadas; esta versão não cria wrappers sem comportamento.

### Inventário de arquivos novos

```text
Api/Integrations/ExperimentalModule.cs
Api/Integrations/Marketplaces/IMarketplaceProvider.cs
Api/Integrations/Shopee/ShopeeModels.cs
Api/Integrations/Shopee/ShopeeRepository.cs
Api/Integrations/Shopee/ShopeeAuthService.cs
Api/Integrations/Shopee/ShopeeClient.cs
Api/Integrations/Shopee/ShopeeProvider.cs
Api/Integrations/Shopee/ShopeeProductService.cs
Frontend/lib/experimental/experimental_registry.dart
Frontend/lib/experimental/shopee/shopee_api.dart
Frontend/lib/experimental/shopee/shopee_screen.dart
Frontend/lib/experimental/shopee/shopee_draft_dialog.dart
Frontend/test/shopee_experimental_test.dart
Verification/Gabiru.ShopeeVerification/Gabiru.ShopeeVerification.csproj
Verification/Gabiru.ShopeeVerification/Program.cs
docs/SHOPEE_EXPERIMENTAL.md
```

## Ativar ou desativar

Configuração ASP.NET:

```json
{
  "ExperimentalFeatures": {
    "ShopeeIntegration": true
  }
}
```

No Azure App Service, a variável equivalente é `ExperimentalFeatures__ShopeeIntegration=true`. Reinicie a API após alterar a configuração. Não é necessário recompilar o frontend: ele consulta `/api/experimental/features` ao abrir a sessão/menu e a área experimental. Reabra a sessão/página para atualizar a estrutura do menu.

Com `false`, nenhum serviço Shopee é registrado, nenhum endpoint `/api/integrations/shopee/*` é mapeado e nenhuma chamada externa acontece. A descoberta autenticada continua retornando `shopeeIntegration: false`. O grupo “Opções em desenvolvimento” desaparece quando não há opções disponíveis. Uma rota direta na web também verifica a flag. Se a descoberta falhar ou o aplicativo estiver sem sessão/no modo somente local, o menu normal continua funcionando e a opção fica oculta.

Se uma configuração recarregável passar de `true` para `false` em execução, o filtro bloqueia novas requisições e o cliente HTTP também verifica a flag. Requisições externas já enviadas podem concluir. Para ligar uma integração não registrada, é obrigatório reiniciar a API.

## Configuração segura da conta

Na tela **Configuração**, salve Partner ID, Shop ID e ambiente (`sandbox` ou `production`). Isso não autoriza a loja nem valida credenciais externas.

As credenciais são resolvidas **somente no servidor**, por empresa, no provedor de configuração já usado pelo ASP.NET. Use user-secrets localmente ou configurações protegidas do App Service/referências ao Key Vault em produção. Não coloque valores reais em `appsettings.json`, no repositório, em URLs internas ou no frontend.

Chaves necessárias (substitua `<empresa>` pelo CompanyId interno; em variáveis de ambiente, troque `:` por `__`):

```text
Shopee:Accounts:<empresa>:PartnerId
Shopee:Accounts:<empresa>:ShopId
Shopee:Accounts:<empresa>:Environment
Shopee:Accounts:<empresa>:PartnerKey
Shopee:Accounts:<empresa>:AccessToken
Shopee:Accounts:<empresa>:RefreshToken
Shopee:Accounts:<empresa>:TokenExpiresAt
```

`TokenExpiresAt` usa ISO 8601 com fuso, por exemplo `2030-01-01T12:00:00Z` (apenas formato ilustrativo). Para testar, são obrigatórios Partner Key, Access Token e expiração futura, além dos três identificadores coincidentes. Partner ID, Shop ID e ambiente do segredo devem ser iguais aos salvos na tela. A checagem impede reutilizar o token de uma loja ao editar o Shop ID na interface. Refresh Token é suportado no armazenamento seguro, mas não é renovado automaticamente nesta versão.

Não existe endpoint para ler/escrever tokens ou Partner Key. A UI recebe somente indicadores de presença e a expiração. A configuração completa de credenciais não é serializada, persistida no banco de produtos, adicionada à fila offline nem gravada em logs. Não é necessária outra chave de criptografia no Mongo: os segredos não são armazenados nessas collections.

## Banco de dados

Collections exclusivas no mesmo banco do sistema (criadas pelo MongoDB somente na primeira gravação):

| Collection | Conteúdo | Isolamento |
| --- | --- | --- |
| `experimental_shopee_settings` | Partner/Shop ID, ambiente, último teste e timestamps; nenhum segredo | `_id = CompanyId` |
| `experimental_shopee_product_links` | ProductId, marketplace, ID/SKU externo opcionais, status, rascunho JSON, timestamps | CompanyId + ProductId; `_id` determinístico por vínculo |
| `experimental_shopee_logs` | ação, produto opcional, instante UTC, resultado, código de erro e resumo sanitizado | CompanyId sempre na consulta |

O rascunho fica no próprio documento de vínculo para salvar de forma atômica e evitar uma quarta collection. O `_id` impede duplicar vínculos com requisições concorrentes. Dados específicos: título, descrição, preço, estoque, peso em kg, dimensões em cm, categoria, marca, logística, imagens por URL, atributos e variações. Nenhum campo é adicionado a Product.

As listas exibem 50 registros por página. Não são criados índices nas collections principais. A versão experimental utiliza os índices `_id` nativos; índices de consulta por empresa/data podem ser adicionados exclusivamente nas collections experimentais se o volume justificar.

Não há limpeza automática neste experimento. Logs não possuem expiração automática. Caso um produto/empresa seja excluído no núcleo, os rascunhos isolados não impedem a exclusão e deixam de aparecer na listagem de produtos; resíduos de integração devem ser removidos nas suas próprias collections por manutenção autorizada. Essa decisão evita acoplar a exclusão de produtos ao módulo experimental.

## Endpoints

Todos exigem a sessão Bearer existente. A área Shopee exige conta verificada e acesso à empresa ativa, reutilizando as regras de `EntityService`. O CompanyId vem da sessão, nunca de um parâmetro do frontend. Produtos só podem ser lidos/preparados se já forem visíveis para essa conta. Há limitação de requisições na área experimental, respostas `no-store` e limite de tamanho nos dados de rascunho.

| Método | Rota | Comportamento |
| --- | --- | --- |
| GET | `/api/experimental/features` | Descoberta autenticada; disponível mesmo com flag desligada |
| GET | `/api/integrations/shopee/settings` | Status e metadados sem segredos |
| PATCH | `/api/integrations/shopee/settings` | Salva IDs/ambiente e invalida último teste |
| POST | `/api/integrations/shopee/test-connection` | Consulta manual da loja; não modifica produtos |
| POST | `/api/integrations/shopee/connect` | 501: OAuth automático futuro |
| POST | `/api/integrations/shopee/sync` | 409: sincronização desativada |
| GET | `/api/integrations/shopee/products?skip=0` | Produtos internos autorizados + status do vínculo |
| GET | `/api/integrations/shopee/products/{id}` | Dados internos resumidos + rascunho separado |
| POST | `/api/integrations/shopee/products/{id}/draft` | Salva rascunho validado, sem publicação |
| DELETE | `/api/integrations/shopee/products/{id}/draft` | Remove apenas vínculo sem ID externo |
| POST | `/api/integrations/shopee/products/{id}/publish` | 501: publicação real futura |
| GET | `/api/integrations/shopee/logs?skip=0` | Logs paginados da empresa |

Rotas frontend: `/development`, `/development/shopee`, `/development/shopee/settings`, `/development/shopee/products`, `/development/shopee/logs`. A navegação pelo menu usa a mesma tela com as seções Visão geral, Configuração, Produtos e Logs. Rotas nomeadas abrem a seção correspondente. As configurações normais do GabiruSystem permanecem separadas.

## Teste de conexão e limites atuais

Somente o botão **Testar conexão**, com credenciais disponíveis, chama a Shopee. `ShopeeClient` concentra a consulta `GET /api/v2/shop/get_shop_info`, assinatura HMAC-SHA256, timeout de 10 segundos e resposta limitada a 256 KiB. Hosts são fixos por ambiente; não há URL de servidor editável nem redirecionamento HTTP automático. O logging automático de URLs desse cliente é removido porque a API Shopee usa tokens na query string.

O resultado “Conectada” exige resposta com dados da loja. Não é inferido pela presença de credenciais nem por HTTP 200 isoladamente. A indicação vale por até 15 minutos após um teste bem-sucedido e nunca além da expiração do token. Um novo teste manual atualiza a indicação. Nenhum timer refaz a consulta. Falhas são apresentadas apenas dentro da área experimental e não disparam alteração no AppController nem recarregamento geral do aplicativo.

A autorização de uma aplicação/loja no portal Shopee, obtenção inicial/renovação de tokens, busca de categorias, envio de imagens, validação de regras comerciais e publicação real **não estão implementadas**. Peso/dimensões/categoria podem ficar incompletos em um rascunho; salvar não significa estar apto para publicação. As imagens são referências HTTPS, sem download/upload feito pelo backend.

A autenticação v2 segue a [referência oficial de autorização da Shopee](https://cdngarenanow-a.akamaihd.net/shopee/seller/seller_cms/c575929f948611337e1249564c2b8ff6/%5BTW%5D%5BOpen%20API%5DAPI%20v1_v2%E6%8E%88%E6%AC%8A%E6%96%B9%E6%B3%95%20%282020_09%29_newnew.pdf). A documentação atual no portal `open.shopee.com` retornou 403 durante esta implementação. O contrato de resposta e a disponibilidade do ambiente devem ser confirmados com uma conta de testes autorizada antes de uso oficial. Nenhuma credencial real foi fornecida ou usada na implementação.

## Logs e privacidade

Logs registram salvar configuração, testar conexão, salvar/excluir rascunho. Respostas externas são reduzidas a resultado/código seguro; nunca armazenar corpo bruto, URL assinada, tokens, Partner Key ou mensagem de exceção que possa conter esses dados. Erros HTTP conservam o status numérico; recusas da Shopee usam `provider_error`; timeout e rede usam códigos próprios. Não habilitar captura indiscriminada de URLs/corpos no monitoramento desse cliente.

## Remoção completa

1. Desative a flag, reinicie a API e encerre o uso das telas experimentais.
2. Remova `Frontend/lib/experimental/shopee/` e o registro Shopee em `experimental_registry.dart`. Se não houver outros experimentos, remova toda `Frontend/lib/experimental/`.
3. Remova os imports/registros de rotas experimentais em `Frontend/lib/app.dart`, e o import, descoberta, itens, grupo/ícone e exclusão do atalho Shopee em `app_shell.dart`.
4. Remova `Api/Integrations/Shopee/` e seus registros/endpoints em `ExperimentalModule.cs`. Se não houver outros provedores, remova toda `Api/Integrations/`, o import e as duas chamadas em `Api/Program.cs`.
5. Remova `ExperimentalFeatures:ShopeeIntegration` do arquivo/configuração do ambiente. Remova `ModuleCollection<T>` de `MongoDbContext` somente se nenhum outro módulo usar esse acesso.
6. Após backup e autorização para apagar dados experimentais, exclua **somente** `experimental_shopee_settings`, `experimental_shopee_product_links` e `experimental_shopee_logs`. Não altere `entity_records`, usuários, produtos, estoque ou vendas.
7. Remova do provedor seguro todas as chaves sob `Shopee:Accounts`, revogue a autorização/tokens no portal Shopee se tiverem sido configurados, e remova esta documentação/verificações específicas se desejar.

A remoção não exige migração de Product nem alterações em regras de cálculo, estoque, pedidos, financeiro ou clientes. Não há APK/web/API publicados automaticamente por esta implementação.

## Verificações locais

`dotnet run --project Verification/Gabiru.ShopeeVerification/Gabiru.ShopeeVerification.csproj` cobre serviços/rotas desligados, autenticação, isolamento de credenciais por empresa/loja/ambiente, token expirado, assinatura, resposta inválida e rejeição de rascunhos inválidos. Usa HTTP simulado para Shopee e um servidor local temporário para verificar rotas; não acessa MongoDB real.

`flutter test --no-pub test/shopee_experimental_test.dart` (em `Frontend`) cobre descoberta desligada, acesso direto com flag desligada, as quatro seções em 360 px com texto ampliado e salvamento exclusivo do rascunho, sem mutação no produto interno. As verificações não substituem um teste autenticado com uma loja sandbox e MongoDB em ambiente de homologação.
