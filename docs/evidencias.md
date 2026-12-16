# Evidências dos testes

## LocalStack 4.14.0: 14/12/2026 às 15:33 (horário de Brasília)

Versão sem código de aplicação, criada do zero pelo `./local.sh` nesta máquina: o Terraform criou 77 recursos sem erro e os 17 cenários passaram. Saída:

```
== Front
OK     200 (esperado 200)  GET / 
== Serviço de Produtos
OK     200 (esperado 200)  GET /produtos 
       -> [{"id":2,"nome":"Mouse","preco":90,"estoque":25},{"id":1,"nome":"Teclado","preco":250,"estoque":10},{"id":3,"nome":"Monitor 24","preco":899.9,"estoque":5}]
OK     200 (esperado 200)  GET /produtos/1 
       -> {"id":1,"nome":"Teclado","preco":250,"estoque":10}
OK     404 (esperado 404)  GET /produtos/99 
       -> {"erro":"produto não encontrado"}
OK     400 (esperado 400)  POST /produtos {"nome":""}
       -> {"message": "Invalid request body"}
OK     201 (esperado 201)  POST /produtos {"nome":"Headset","preco":150,"estoque":3}
       -> {"id":4,"nome":"Headset","preco":150,"estoque":3}
== Serviço de Pedidos
OK     201 (esperado 201)  POST /pedidos {"produtoId":1,"quantidade":2}
       -> {"id":1,"produtoId":1,"produto":"Teclado","quantidade":2,"total":500}
OK     200 (esperado 200)  GET /pedidos/1 
       -> {"id":1,"produtoId":1,"produto":"Teclado","quantidade":2,"total":500}
OK     200 (esperado 200)  GET /produtos/1 
       -> {"id":1,"nome":"Teclado","preco":250,"estoque":8}
OK     404 (esperado 404)  POST /pedidos {"produtoId":99,"quantidade":1}
       -> {"erro":"produto não encontrado"}
OK     409 (esperado 409)  POST /pedidos {"produtoId":1,"quantidade":999}
       -> {"erro":"estoque insuficiente"}
OK     400 (esperado 400)  POST /pedidos {"produtoId":0}
       -> {"message": "Invalid request body"}
OK     404 (esperado 404)  GET /pedidos/999999 
       -> {"erro":"pedido não encontrado"}
OK     200 (esperado 200)  GET /pedidos 
       -> [{"id":1,"produtoId":1,"produto":"Teclado","quantidade":2,"total":500}]
== Serviço de Produtos fora do ar (tabela trocada por uma inexistente)
OK     503 (esperado 503)  POST /pedidos {"produtoId":1,"quantidade":1}
       -> {"erro":"serviço de produtos indisponível"}
OK     200 (esperado 200)  GET /pedidos/1 
       -> {"id":1,"produtoId":1,"produto":"Teclado","quantidade":2,"total":500}
OK     201 (esperado 201)  POST /pedidos {"produtoId":1,"quantidade":1}
       -> {"id":2,"produtoId":1,"produto":"Teclado","quantidade":1,"total":250}

Todos os testes passaram.
```

## Front

No Chrome sem janela, a página aberta no endereço da API cadastrou a Webcam, que recebeu o código 5, e fez um pedido de 3 teclados: a tabela de produtos mostrou o estoque do Teclado caindo de 7 para 4 sem recarregar a página.
