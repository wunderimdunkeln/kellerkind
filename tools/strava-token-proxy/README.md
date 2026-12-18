# Strava-Token-Dienst

Kleiner Cloudflare Worker, der das Strava-Client-Secret hält. Die App
schickt ihm nur den Anmeldecode bzw. das Refresh-Token, der Worker ergänzt
Client-ID und Secret und reicht die Anfrage an Strava weiter. So steckt das
Secret nicht mehr in der `.exe`, wo es jeder auslesen kann.

Der Free-Plan von Cloudflare reicht (100.000 Anfragen pro Tag).

## Einrichten (einmalig, ca. 10 Minuten)

1. Kostenloses Konto auf <https://dash.cloudflare.com> anlegen.
2. Im Strava-API-Bereich (<https://www.strava.com/settings/api>) das
   **Client Secret zurücksetzen**. Das alte steckt in den bisher
   veröffentlichten Releases und gilt als bekannt.
3. In diesem Ordner:
   ```
   npx wrangler login
   npx wrangler secret put STRAVA_CLIENT_ID       # Client-ID eingeben
   npx wrangler secret put STRAVA_CLIENT_SECRET   # neues Secret eingeben
   npx wrangler deploy
   ```
   `deploy` gibt die Adresse aus, z. B.
   `https://kellerkind-strava-token.<name>.workers.dev`.
4. Im GitHub-Repo unter *Settings → Secrets and variables → Actions*:
   - unter **Variables** `STRAVA_TOKEN_URL` =
     `https://kellerkind-strava-token.<name>.workers.dev/token` anlegen,
   - das Secret `STRAVA_CLIENT_SECRET` **löschen**.
     `STRAVA_CLIENT_ID` bleibt (die ID ist nicht geheim).

Ohne Dashboard geht Schritt 3 auch dort: *Workers & Pages → Create →
Worker*, den Inhalt von `worker.js` einfügen, unter *Settings → Variables*
die beiden Werte als **Secret** anlegen.

## Prüfen

```
curl -X POST https://…workers.dev/token -d grant_type=refresh_token -d refresh_token=x
```
liefert eine Fehlermeldung von Strava (`invalid`), nicht „unsupported“ oder
404. Dann ist der Dienst erreichbar und spricht mit Strava.
