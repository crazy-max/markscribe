variable "GO_VERSION" {
  default = null
}

variable "DESTDIR" {
  default = "./bin"
}

target "_common" {
  args = {
    GO_VERSION = GO_VERSION
  }
}

group "default" {
  targets = ["image-local"]
}

target "image" {
  inherits = ["_common"]
  target = "image"
  tags = ["markscribe:local"]
}

target "image-local" {
  inherits = ["image"]
  output = ["type=docker"]
}

target "binary" {
  inherits = ["_common"]
  target = "binary"
  output = ["${DESTDIR}/build"]
}

group "validate" {
  targets = ["lint", "gopls-analyze"]
}

target "lint" {
  inherits = ["_common"]
  target = "lint"
  output = ["type=cacheonly"]
}

target "gopls-analyze" {
  inherits = ["lint"]
  target = "gopls-analyze"
}

target "test" {
  inherits = ["_common"]
  target = "test-coverage"
  output = ["${DESTDIR}/coverage"]
}
