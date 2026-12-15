# Rota — rastreador pessoal para iPhone (1.1)

Aplicativo nativo SwiftUI, iOS 26 ou posterior. O layout adota Liquid Glass, barra nativa de duas abas, tema automático/claro/escuro, indicadores com filtros, cadastro e gestão local de encomendas.

## O que funciona

- Adicionar um código de rastreio, nome, transportadora e status inicial.
- Filtrar pelo total, em rota, em trânsito ou entregues; pedidos sem informação ficam no total, sem inventar status.
- Pressionar um card para alterar status, renomear, copiar ou excluir.
- Abrir detalhes e consultar histórico e previsão quando a integração os disponibiliza.
- Guardar CPF e token no Keychain. Os pedidos ficam em arquivo local protegido.
- Busca ao abrir, puxar para atualizar ou tocar em Buscar agora, **quando um serviço autorizado estiver conectado**.
- Preservar status manual até voltar para Automático.
- Evitar reimportar códigos excluídos, até liberar a importação nos Ajustes ou recadastrar o código manualmente.

O projeto não possui dados de demonstração, rastreamento fictício, credenciais, telemetria nem chave de serviço de terceiros pré-configurada. A API de rastreamento oficial dos Correios é restrita; cadastrar o CPF por si só não viabiliza a busca automática. O app oferece consulta assistida e importação de histórico pelo portal oficial dos Correios, integração por token com a API Rastro (restrita ao contrato do remetente), 17TRACK v2.4 com sua chave pessoal e um conector configurável para serviços autorizados. Não envie CPF para serviços desconhecidos.

## Gerar Rota.ipa sem Mac (GitHub Actions)

1. Extraia o ZIP, entrando na pasta interna `Rota`.
2. Crie um repositório **privado** no GitHub (por exemplo, `rota-ios`), vazio e com Actions habilitado. Não inclua CPF nem tokens pessoais nos arquivos ou commits.
3. No terminal, na pasta do projeto, execute:

```bash
git init -b main
git add .
git commit -m "Rota iOS"
git remote add origin https://github.com/SEU_USUARIO/rota-ios.git
git push -u origin main
```

Autentique-se com o GitHub CLI (`gh auth login`) ou outro método suportado pelo GitHub, se necessário. O workflow começa automaticamente no push à branch main; também pode ser iniciado manualmente em **Actions → Build Rota IPA → Run workflow**.

4. Na execução concluída com sucesso, baixe o artefato **Rota-IPA** e extraia o arquivo `Rota.ipa`.
5. Importe o IPA em um instalador de sideload compatível, como SideStore ou AltStore, para assinar com sua conta Apple e instalar. O IPA gerado é propositalmente não assinado; a instalação depende da configuração de sideload e das restrições do iOS.

O workflow usa o runner macos-26-intel e XcodeGen para criar o projeto, compilar para iPhone arm64, empacotar `Payload/Rota.app` e verificar o ZIP. O GitHub pode contabilizar minutos de compilação conforme o plano do repositório.

## Se você tem Mac

Instale o Xcode com SDK iOS 26 ou posterior e o XcodeGen (`brew install xcodegen`). Dentro da pasta:

```bash
xcodegen generate
open Rota.xcodeproj
```

O projeto é configurado sem assinatura para CI. Para executar no aparelho pelo Xcode, altere a configuração CODE_SIGNING_ALLOWED para YES, selecione sua equipe e habilite a assinatura automática. Para produzir um IPA sem assinatura no terminal:

```bash
xcodebuild -project Rota.xcodeproj -scheme Rota -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
bash scripts/package-ipa.sh DerivedData/Build/Products/Release-iphoneos/Rota.app dist/Rota.ipa
```

## Conectar uma integração real

Em Ajustes → Serviço autorizado, cadastre o endpoint HTTPS **somente de um serviço autorizado e confiável** que implemente o contrato abaixo. Nenhum endereço vem configurado. Eventualmente pode ser um backend pessoal que tenha uma integração oficial/contratada.

O app envia POST, Content-Type application/json, e opcionalmente Authorization: Bearer TOKEN. Redirecionamentos HTTP não são seguidos. Exemplo de corpo com valores fictícios e CPF omitido:

```json
{"codes":["AB123456789BR"]}
```

Quando houver CPF cadastrado, o campo `cpf` conterá os 11 dígitos. A resposta esperada:

```json
{
  "parcels": [
    {
      "code": "AB123456789BR",
      "name": "Minha encomenda",
      "carrier": "Correios",
      "status": "in_transit",
      "updatedAt": "2026-12-15T12:00:00Z",
      "estimatedDelivery": "2026-12-18T20:00:00Z",
      "movements": [
        {"date":"2026-12-15T12:00:00Z","description":"Em transferência","location":"São Paulo"}
      ]
    }
  ]
}
```

Status aceitos: `unknown`, `in_transit`, `out_for_delivery`, `delivered`. Campos opcionais: name, carrier, updatedAt, estimatedDelivery, movements e location. Datas em ISO-8601. Respostas 2xx com JSON válido são processadas; falhas preservam os dados anteriores. A consulta deve retornar somente encomendas autorizadas ao usuário e seus códigos.

## Validação e limitações

O projeto foi elaborado em Linux e não compilado com Xcode neste ambiente. A primeira execução do workflow é a verificação real da compilação iOS. A compatibilidade final com SideStore e o comportamento visual precisam ser testados no iPhone. Notificações push/atualização em segundo plano e consulta automática universal por CPF não fazem parte da versão 1.


## Rastreamento na versão 1.1

- Correios: em Encomendas ou Ajustes, toque em consultar pelo CPF (se um CPF estiver salvo) ou abra os detalhes de uma encomenda para consultar pelo código. Faça a consulta normalmente no portal oficial, expanda os eventos e toque em Importar histórico. O importador lê somente o texto visível, com confirmação antes de salvar. Se a página mudar ou não expuser os eventos, é possível colar o texto da consulta. Não contorna CAPTCHA, autenticação ou restrições de acesso.
- API Rastro: em Ajustes, conecte o token Bearer emitido oficialmente para seu contrato. A API só consulta objetos autorizados. Tokens expirados precisam ser substituídos.
- 17TRACK: em Ajustes, conecte sua chave de API pessoal. O Rota consulta os códigos em lotes; registra apenas números explicitamente não registrados. A primeira resposta pode demorar alguns minutos. Nunca envia seu CPF ao 17TRACK. A chave permanece no Keychain.
- Serviço personalizado: mantém o contrato anterior, incluindo busca por CPF quando o serviço tiver acesso autorizado.
- Sem uma integração automática, a busca pelo CPF é assistida no portal oficial; não existe uma promessa de consulta automática universal por CPF.
- Nenhuma credencial, CPF ou código real é incluído no repositório.
