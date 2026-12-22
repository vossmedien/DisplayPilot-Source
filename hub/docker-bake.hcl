variable "REGISTRY" {
  default = "local"
}

variable "TAG" {
  default = "dev"
}

group "default" {
  targets = ["api", "web"]
}

target "shared" {
  context = "."
  platforms = ["linux/amd64", "linux/arm64"]
}

target "api" {
  inherits = ["shared"]
  dockerfile = "apps/api/Dockerfile"
  tags = ["${REGISTRY}/displaypilot-hub-api:${TAG}"]
}

target "web" {
  inherits = ["shared"]
  dockerfile = "apps/web/Dockerfile"
  tags = ["${REGISTRY}/displaypilot-hub-web:${TAG}"]
}
