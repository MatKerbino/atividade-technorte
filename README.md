# TechNorte: microsserviços com API Gateway, sem código de aplicação

Protótipo da atividade prática "Arquitetura Orientada a Microsserviços com API Gateway" (UEPA). A rede de lojas TechNorte separa o catálogo de produtos do módulo de pedidos e unifica o acesso por um API Gateway.

O diferencial: não há nenhuma linha de código de aplicação. Tudo o que seria escrito numa linguagem de programação é feito por serviços gerenciados da AWS, configurados com Terraform e executados no LocalStack, na máquina local.

## Arquitetura

| Serviço do enunciado | Diretório | Implementação | Responsabilidade |
|---|---|---|---|
| API Gateway (porta 3000) | `gateway/` | API Gateway REST | Ponto único de entrada. Valida o corpo, encaminha `/produtos` e `/pedidos`, serve o front na raiz e limita a 20 requisições por segundo. |
| Serviço de Produtos | `produtos/` | DynamoDB acessado direto pelo gateway + Step Functions Express no cadastro | Catálogo: código, nome, preço e estoque. Dá baixa no estoque. |
| Serviço de Pedidos | `pedidos/` | Step Functions Express + DynamoDB | Registra pedidos. Pelo gateway, consulta o produto, dá baixa no estoque e calcula o total. |

![Arquitetura](docs/arquitetura.png)

Cada serviço é um módulo Terraform com a sua tabela, o seu papel IAM e as suas rotas. As dependências de cada módulo ficam no seu `versions.tf`.

O que substituiu o código:

| Responsabilidade | Recurso da AWS |
|---|---|
| Validar a entrada (400) | Modelo JSON Schema no API Gateway |
| Listar e consultar produtos | Integração direta API Gateway → DynamoDB |
| Baixar o estoque sem deixar ficar negativo | Atualização condicional do DynamoDB |
| Validar o produto, baixar o estoque e calcular o total | Fluxo do Step Functions com JSONata |
| Gerar códigos sequenciais de produto e de pedido | Contador atômico no DynamoDB |
| Servir o front | `index.html` no S3, entregue pelo gateway em `GET /` |

## Endpoints

| Método e rota | Corpo | Respostas |
|---|---|---|
| `GET /` | | 200 com o front |
| `GET /produtos` | | 200 |
| `GET /produtos/{id}` | | 200, 404 |
| `POST /produtos` | `{"nome":"Headset","preco":150,"estoque":3}` | 201 com o código gerado, 400 |
| `POST /produtos/{id}/baixa` | `{"quantidade":2}` | 200, 409 (uso interno do fluxo de Pedidos) |
| `POST /pedidos` | `{"produtoId":1,"quantidade":2}` | 201, 400, 404, 409, 503 |
| `GET /pedidos` | | 200 |
| `GET /pedidos/{id}` | | 200, 404 |

Um pedido de 2 teclados devolve:

```json
{"id":1,"produtoId":1,"produto":"Teclado","quantidade":2,"total":500}
```

## Rodar no LocalStack

Precisa de Docker e Terraform.

```bash
./local.sh
```

O script sobe o LocalStack 4.14.0 (a última versão que roda sem conta), aplica o Terraform, roda os 17 testes e mostra o endereço da API, no formato `http://ID.execute-api.localhost.localstack.cloud:3000/api`. Abra esse endereço no navegador para usar o front. Para desligar, rode `./local.sh parar`.

Os arquivos de `localstack/` só trocam endereços e credenciais para o LocalStack e fixam o provider da AWS na versão 6.0.0, porque as versões mais novas esperam um campo de status que o LocalStack 4.14.0 não devolve.

## Testes

```bash
./teste.sh URL_DA_API
```

São 14 cenários com curl, conferindo código HTTP e conteúdo. Com `SIMULAR_FALHA=1` são 17: o script também tira o Serviço de Produtos do ar (troca a variável de estágio `tabelaProdutos` por uma tabela que não existe), confere o 503 ao criar pedido e o 200 ao consultar pedidos, e religa. Precisa da AWS CLI apontando para o ambiente testado.

A coleção do Postman está em `docs/technorte.postman_collection.json`; ajuste a variável `baseUrl`.

## Limitações

- A API é aberta, sem autenticação. A rota de baixa está configurada com autorização IAM, mas o LocalStack gratuito não confere a assinatura.
- A baixa de estoque e a gravação do pedido não são uma transação: se a gravação falhar depois da baixa, o estoque fica menor que o real.
- Um id de produto que não é número responde 503, porque o DynamoDB recusa a chave.
