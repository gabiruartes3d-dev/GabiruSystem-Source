# Tarifas de energia e custo de impressão

## Fonte e limitações

As tarifas são importadas do conjunto oficial da [ANEEL — Tarifas de aplicação das distribuidoras](https://dadosabertos.aneel.gov.br/pt_BR/dataset/tarifas-distribuidoras-energia-eletrica), recurso `fcf2906c-7c32-4b9b-a637-054e7a5234f4`. A API DataStore oficial permite filtrar por CNPJ e paginar registros sem baixar o CSV completo, que atualmente tem dezenas de megabytes. A aplicação não consulta a ANEEL em segundo plano: um administrador inicia cada importação manualmente, e usuários consultam somente a base MongoDB local.

A fonte identifica distribuidora/CNPJ, subgrupo tarifário, classe, subclasse, modalidade, posto, componente TE/TUSD, unidade e vigência. Não informa município/UF; esses campos são guardados no perfil para identificação, mas não servem para inferir distribuidora. O usuário informa o CNPJ da distribuidora. O campo ANEEL `DscSubGrupo` corresponde ao B1; `DscSubClasse` identifica a subclasse (Residencial). Algumas contas podem incluir tributos, bandeiras e iluminação pública que não fazem parte da tarifa publicada, por isso o cálculo usa a tarifa de aplicação sem esses componentes.

## Importação e histórico

Em **Configurações → Energia elétrica**, informe o CNPJ da distribuidora e escolha atualizar/importar. A operação é permitida a administradores e ao proprietário SaaS. Por distribuidora, uma importação bem-sucedida estabelece uma pausa de 24 horas; a rota também permite no máximo uma tentativa a cada 30 segundos por endereço IP. Assim, cliques repetidos não voltam a consultar a fonte no mesmo dia. A API consulta o DataStore em páginas de até 5.000 linhas, importa somente registros `Tarifa de Aplicação` com unidade de energia kWh ou MWh, converte MWh para R$/kWh e grava TE, TUSD, total e campos originais relevantes. Tarifas de demanda e outras unidades são ignoradas. Os registros são identificados por hash determinístico e atualizados por upsert; tarifas antigas permanecem. Cada tentativa tem status e erro registrados em `aneel_tariff_import_logs`.

Após a importação, a configuração da empresa seleciona a tarifa vigente B1, classe Residencial, modalidade Convencional, sem posto horário e consumo ativo. Se o CNPJ não tiver tarifa correspondente, o sistema mostra indisponível; o administrador pode importar outro CNPJ. A tarifa manual é uma escolha separada e não substitui a tarifa ANEEL.

## Cálculo e energia solar

O consumo estimado é potência da impressora (W) × tempo (h) ÷ 1.000. O custo usa kWh × tarifa em R$/kWh com precisão integral; o formato monetário arredonda apenas ao mostrar valores. A precificação salva consumo, tarifa aplicada, fonte e vigência junto ao produto como fotografia dos dados usados. Pedidos reaproveitam essa tarifa salva.

Sem energia solar, aplica-se a tarifa selecionada. Com solar, usa-se a média ponderada configurável:

`custo = kWh × (fração da rede × tarifa da rede + fração própria × custo configurado da energia própria)`

A fração própria é o complemento do percentual da rede. Se ela for maior que zero, é obrigatório informar um custo próprio; não se presume custo zero. Essa estimativa não modela compensação de créditos, demanda, impostos, bandeiras ou regras específicas de conexão.

## Exemplo Coelba

Como validação de referência, a planilha oficial da Neoenergia Coelba para vigência de 22/04/2026 a 21/04/2027 lista B1 residencial convencional — consumo ativo — com TUSD R$ 0,620080/kWh e TE R$ 0,257650/kWh, total R$ 0,877730/kWh. Esses valores não são constantes do código; a importação deve obtê-los do DataStore da ANEEL. Uma peça que consome 0,180 kWh resulta em R$ 0,1579914 antes da formatação.

Fonte complementar de conferência: [planilha tarifária oficial Neoenergia Coelba](https://www.neoenergia.com/documents/d/bahia/01_neoenergia-coelba_tarifas-de-energia-eletrica_abr2026_reh_n-3-578_grupo-b?download=true). A fonte oficial da ANEEL pode ser atualizada após esta referência; a data de vigência importada é exibida e persistida.

## API e dados

- `GET /api/energy/tariffs/current?cnpj=<14 dígitos>`: consulta apenas o histórico MongoDB já importado.
- `GET /api/energy/tariffs/history?cnpj=<14 dígitos>`: lista vigências importadas para consulta histórica.
- `POST /api/energy/tariffs/update` com `{ "cnpj": "..." }`: busca e importa a fonte oficial; apenas admin/proprietário SaaS.
- `GET /api/energy/tariffs/logs`: logs de importação; apenas admin/proprietário SaaS.
- MongoDB: `aneel_tariffs` (histórico e vigências), `aneel_tariff_import_logs` (execuções), `entity_records` entidade `Company` (configuração escolhida).

## Verificação

Compile a API com `dotnet build Api/Gabiru.Api.csproj`. Na interface, selecione o CNPJ oficial da distribuidora e atualize as tarifas; depois confirme a vigência e a tarifa no painel e crie uma precificação. Para Coelba, confira uma linha ANEEL B1/RESIDENCIAL/CONVENCIONAL/Consumo Ativo contra a referência acima. O endpoint de consulta local permite validar a gravação sem fazer nova chamada externa. Em ambiente sem conexão com o DataStore, a importação registra a falha e os dados existentes continuam disponíveis.
