#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

CONTAINER=technorte-localstack
desligar() {
  docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
  docker ps -aq --filter "name=^${CONTAINER}-lambda-" | xargs -r docker rm -f >/dev/null
}
if [ "${1:-}" = parar ]; then
  desligar
  echo "LocalStack parado."
  exit 0
fi

echo "== Subindo o LocalStack"
desligar
docker run -d --name "$CONTAINER" -p 127.0.0.1:4566:4566 -p 127.0.0.1:3000:3000 \
  -e GATEWAY_LISTEN=0.0.0.0:4566,0.0.0.0:3000 \
  -v /var/run/docker.sock:/var/run/docker.sock \
  localstack/localstack:4.14.0 >/dev/null
for _ in $(seq 1 60); do
  curl -s localhost:4566/_localstack/health | grep -q '"stepfunctions"' && break
  sleep 2
done

echo "== Criando a infraestrutura com o mesmo Terraform da AWS"
rm -rf .localstack-tf && mkdir .localstack-tf
cp gateway/*.tf localstack/*.tf .localstack-tf/
unset AWS_PROFILE
terraform -chdir=.localstack-tf init -input=false >/dev/null
terraform -chdir=.localstack-tf apply -auto-approve -input=false -no-color > .localstack-tf/apply.log 2>&1 \
  || { tail -30 .localstack-tf/apply.log; exit 1; }
grep 'Apply complete' .localstack-tf/apply.log
API=$(terraform -chdir=.localstack-tf output -raw api_url)

echo "== Testando pelo API Gateway local: $API"
export AWS_ENDPOINT_URL=http://localhost:4566 AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_DEFAULT_REGION=us-east-1
SIMULAR_FALHA=1 ./teste.sh "$API"

echo
echo "API local: $API"
echo "Para desligar: ./local.sh parar"
