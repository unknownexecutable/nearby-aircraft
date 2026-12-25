# Nearby Aircraft

A Home Screen widget that shows the aircraft around you on a small radar map, live from [adsb.lol](https://adsb.lol), over [OpenStreetMap](https://www.openstreetmap.org/copyright) data.

- `widget.js`: the widget. The same file runs as a Claude widget and in the app.
- `app/`: an iPhone app (iOS 17 or later) that carries the widget, so it needs no Claude. `app/Shared/host.js` and `Engine.swift` run `widget.js`.
- `widget.json`, `replies.json`, `states.json`: for the Claude version.
