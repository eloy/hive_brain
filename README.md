# HiveBrain

**TODO: Add description**

## Installation

If [available in Hex](https://hex.pm/docs/publish), the package can be installed
by adding `hive_brain` to your list of dependencies in `mix.exs`:

```elixir
def deps do
  [
    {:hive_brain, "~> 0.1.0"}
  ]
end
```

Documentation can be generated with [ExDoc](https://github.com/elixir-lang/ex_doc)
and published on [HexDocs](https://hexdocs.pm). Once published, the docs can
be found at [https://hexdocs.pm/hive_brain](https://hexdocs.pm/hive_brain).


# Generate certs
# openssl req -x509 -newkey rsa:4096 -keyout key.pem -out cert.pem -sha256 -days 3650 -nodes -subj "/C=XX/ST=StateName/L=CityName/O=CompanyName/OU=CompanySectionName/CN=CommonNameOrHostname"


## Generate CA cert

openssl genrsa -out root_ca_key.key 2048
openssl req -x509 -new -nodes -key root_ca_key.key -sha256 -days 1024 -out root_ca_cert.pem

# Generate the client cert and sign with the ca

openssl genrsa -out server_cert.key 2048
openssl req -new -key server_cert.key -out server_cert_csr.csr

openssl x509 -req -in server_cert_csr.csr -CA root_ca_cert.pem -CAkey root_ca_key.key -CAcreateserial -out server_cert.pem -days 3650 -sha256
