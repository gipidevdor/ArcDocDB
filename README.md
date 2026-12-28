<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/img/mark-dark.svg">
  <img src="assets/img/mark-light.svg" alt="" width="32" height="32">
</picture>

# ArcDocDB

An append-only document database written in Common Lisp.

[Online manual](https://gipidevdor.github.io/ArcDocDB/) · [Code reference](https://gipidevdor.github.io/ArcDocDB/api/index.html) · [Roadmap](docs/roadmap.md)

<a id="status"></a>

**In development.** The [M1 service](docs/implementazione/README.md) exposes one
document namespace (a *Serie*) over a local Unix socket. A single writer appends
changes. Closed segments are immutable. The engine verifies each document it reads.

<a id="start"></a>

## Try it locally

Use [SBCL 2.6.9 and `make`](CONTRIBUTING.md#ambiente) on Linux x86-64 or macOS ARM64.

```sh
git clone https://github.com/gipidevdor/ArcDocDB.git
cd ArcDocDB
make docs-examples
```

The [Lisp example](docs/lisp-api.md) writes a document in a private temporary
directory, restarts the service, reads the document back and deletes it.

Follow the [setup guide](docs/implementazione/production-unix-m1.md#ingressi-eseguibili)
to run the server and client separately. Run `make check` to verify the repository.

## Read

[Documentation](docs/README.md) · [Architecture](docs/architettura.md) · [NNTP use case](docs/valutazione/caso-duso-nntp.md) · [Changes](CHANGELOG.md)

[Contributing](CONTRIBUTING.md) · [CI](https://github.com/gipidevdor/ArcDocDB/actions/workflows/ci.yml) · [Security](SECURITY.md) · [BSD 2-Clause](LICENSE) · [Third-party notices](THIRD-PARTY-NOTICES.txt)
