# hello-node

The smallest app that fits the paved road: one file, no dependencies, listens on `$PORT` and answers
`GET /health` with `{"ok":true,"version":"<APP_VERSION>"}`.

The template repository's own CI uses it to prove the road works: on every pull request it is built, tested, put in
a container, scanned, checked for running as non-root, started, and asked for `/health`. Client copies do not get
this folder.

```bash
npm test                     # the health test
npm start                    # http://localhost:8080/health
docker build -t hello . && docker run -p 8080:8080 -e APP_VERSION=local hello
```
