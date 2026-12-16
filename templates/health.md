# The /health endpoint

The pipeline checks `GET /health` in CI, on every preview, on the new revision before it gets traffic, on production
after the switch, and every 15 minutes after that. It needs:

- HTTP 200, no sign-in (it is the one path excluded from preview sign-in), and no secrets or personal data in the answer;
- the version in the body, so the pipeline knows the *new* code answers, for example `{"ok":true,"version":"a1b2c3d"}`
  with `version` read from the `APP_VERSION` environment variable.

Node (Express): `app.get('/health', (_, res) => res.json({ ok: true, version: process.env.APP_VERSION }))`

ASP.NET Core: `app.MapGet("/health", () => new { ok = true, version = Environment.GetEnvironmentVariable("APP_VERSION") });`
