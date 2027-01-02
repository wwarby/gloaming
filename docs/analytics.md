# Usage analytics

The Gloaming **app** sends no analytics.

The **website** (gloaming.unreasonablypopular.com) loads the anonymous, cookie-free usage script `https://i.unreasonablypopular.com/s.js` with site ID `gloaming-site` on every page. It stores nothing on the device, sends nothing on localhost or with Global Privacy Control on, and honours the opt-out link on `privacy.html`. What it collects is described on that page.

| Event | When it fires | Properties |
| --- | --- | --- |
| `page_view` | Each page load | path, title, width class, referrer host, UTM |
| `page_leave` | Leaving or hiding the page | visible time (ms), scroll depth bucket |
| `download` | A click on a DMG download link | `placement`: `hero` (main button) or `install` (install steps) |
| `outbound_click` | A click on any link to another site, downloads included (GitHub, wwarby.com) | `host` |
| `not_found` | Viewing the 404 page | path |

There are no App Store or Play links: Gloaming is only distributed as a DMG on GitHub Releases, so `download` takes the place of `store_click`.
