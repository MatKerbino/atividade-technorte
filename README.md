# TechNorte: microsserviços com API Gateway, sem código de aplicação

Protótipo da atividade prática "Arquitetura Orientada a Microsserviços com API Gateway" (UEPA). A rede de lojas TechNorte separa o catálogo de produtos do módulo de pedidos, e todo acesso externo passa por um API Gateway.

O projeto não tem código de aplicação. Validação, consultas, controle de estoque e criação de pedidos ficam a cargo de serviços gerenciados da AWS, configurados com Terraform. Tudo roda no LocalStack, na máquina local.

Os slides da apresentação estão em `docs/apresentacao-technorte.pdf`.

## Arquitetura

| Serviço do enunciado | Diretório | Implementação | Responsabilidade |
|---|---|---|---|
| API Gateway (porta 3000) | `gateway/` | API Gateway REST | Ponto único de entrada. Valida o corpo, encaminha `/produtos` e `/pedidos`, serve o front na raiz e limita a 20 requisições por segundo. |
| Serviço de Produtos | `produtos/` | DynamoDB acessado direto pelo gateway + Step Functions Express no cadastro | Catálogo: código, nome, preço e estoque. Dá baixa no estoque. |
| Serviço de Pedidos | `pedidos/` | Step Functions Express + DynamoDB | Registra pedidos. Pelo gateway, consulta o produto, dá baixa no estoque e calcula o total. |

![Arquitetura](docs/arquitetura.png)

Cada serviço é um módulo Terraform com tabela, papel IAM e rotas próprios. As dependências de cada módulo ficam no `versions.tf` dele.

A tabela abaixo mostra que recurso da AWS faz o trabalho que antes estaria em código:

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

O diagrama de sequência abaixo mostra a criação de um pedido com os casos 201, 404, 409 e 503.

![Fluxo do pedido](docs/sequencia.png)

## Rodar no LocalStack

Precisa de Docker e Terraform.

```bash
./local.sh
```

O script sobe o LocalStack 4.14.0, a última versão que roda sem conta, aplica o Terraform e roda os testes. No fim ele mostra o endereço da API, no formato `http://ID.execute-api.localhost.localstack.cloud:3000/api`. Abra esse endereço no navegador para usar o front. Para desligar, rode `./local.sh parar`.

Os arquivos de `localstack/` trocam endereços e credenciais para o LocalStack. Eles também fixam o provider da AWS na versão 6.0.0: as versões mais novas esperam da REST API um campo de status que o LocalStack 4.14.0 não devolve.

## Testes

```bash
./teste.sh URL_DA_API
```

O script roda 14 cenários com curl e confere o código HTTP e o conteúdo de cada resposta. Com `SIMULAR_FALHA=1`, que é como o `local.sh` chama, entram mais 3: o Serviço de Produtos sai do ar, um pedido novo tem de dar 503 e a consulta de pedidos tem de continuar dando 200. Para derrubar o serviço, o script troca a variável de estágio `tabelaProdutos` por uma tabela que não existe. Depois ele desfaz a troca e confere que o pedido volta a dar 201. Esse modo precisa da AWS CLI apontando para o ambiente testado.

## Limitações

- A API é aberta, sem autenticação. A rota de baixa está configurada com autorização IAM, mas o LocalStack gratuito não confere a assinatura.
- A baixa de estoque e a gravação do pedido não são uma transação. Se a gravação falhar depois da baixa, o estoque fica menor que o real.
- Um id de produto que não é número responde 503, porque o DynamoDB recusa a chave.
