#!/usr/bin/env bash
set -uo pipefail

API=${1:?uso: ./teste.sh URL_DA_API}
CORPO=$(mktemp)
trap 'rm -f "$CORPO"' EXIT
falhas=0

checar() {
  local esperado=$1 metodo=$2 caminho=$3 dados=${4:-} contem=${5:-}
  local args=(-s -m 30 -o "$CORPO" -w '%{http_code}' -X "$metodo" "$API$caminho")
  [ -n "$dados" ] && args+=(-H 'Content-Type: application/json' -d "$dados")
  local codigo
  codigo=$(curl "${args[@]}")
  local situacao=OK
  if [ "$codigo" != "$esperado" ] || { [ -n "$contem" ] && ! grep -q "$contem" "$CORPO"; }; then
    situacao=FALHOU
    falhas=$((falhas + 1))
  fi
  printf '%-6s %s (esperado %s)  %s %s %s\n       -> %s\n' "$situacao" "$codigo" "$esperado" "$metodo" "$caminho" "$dados" "$(head -c 300 "$CORPO")"
}

tabela_produtos() {
  local id=${API#*://}
  aws apigateway update-stage --rest-api-id "${id%%.*}" --stage-name "${API##*/}" \
    --patch-operations "op=replace,path=/variables/tabelaProdutos,value=$1" >/dev/null
}

echo "== Front"
checar 200 GET "/" "" 'TechNorte'

echo "== Serviço de Produtos"
checar 200 GET "/produtos" "" '"Teclado"'
checar 200 GET "/produtos/1" "" '"preco":250'
checar 404 GET "/produtos/99"
checar 400 POST "/produtos" '{"nome":""}'
checar 201 POST "/produtos" '{"nome":"Headset","preco":150,"estoque":3}' '"id":4'

echo "== Serviço de Pedidos"
checar 201 POST "/pedidos" '{"produtoId":1,"quantidade":2}' '"total":500'
id=$(grep -o '"id":[0-9]*' "$CORPO" | cut -d: -f2)
checar 200 GET "/pedidos/${id:-0}" "" '"produto":"Teclado"'
checar 200 GET "/produtos/1" "" '"estoque":8'
checar 404 POST "/pedidos" '{"produtoId":99,"quantidade":1}'
checar 409 POST "/pedidos" '{"produtoId":1,"quantidade":999}'
checar 400 POST "/pedidos" '{"produtoId":0}'
checar 404 GET "/pedidos/999999"
checar 200 GET "/pedidos" "" '"total"'

if [ "${SIMULAR_FALHA:-0}" = 1 ]; then
  echo "== Serviço de Produtos fora do ar (tabela trocada por uma inexistente)"
  TABELA=${TABELA_PRODUTOS:-technorte-produtos}
  tabela_produtos fora-do-ar
  trap 'tabela_produtos "$TABELA"; rm -f "$CORPO"' EXIT
  sleep 2
  checar 503 POST "/pedidos" '{"produtoId":1,"quantidade":1}' 'indispon'
  checar 200 GET "/pedidos/${id:-0}" "" '"produto":"Teclado"'
  tabela_produtos "$TABELA"
  trap 'rm -f "$CORPO"' EXIT
  sleep 2
  checar 201 POST "/pedidos" '{"produtoId":1,"quantidade":1}' '"total":250'
fi

echo
if [ "$falhas" -eq 0 ]; then
  echo "Todos os testes passaram."
else
  echo "$falhas teste(s) falharam."
  exit 1
fi
