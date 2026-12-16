variable "url_api" {
  default = "http://%s.execute-api.localhost.localstack.cloud:3000"
}

variable "endpoint_invocacao" {
  default = "http://localhost:4566/restapis/%s"
}
