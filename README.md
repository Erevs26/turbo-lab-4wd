# Turbo Lab 4WD

Gioco per Android (poi iOS) in cui costruisci una mini auto 4WD pezzo per pezzo e la porti in gara contro bot e altri giocatori. Fatto con Godot 4.7.

Documento di progetto: https://claude.ai/artifact/CgU2tKXxwfZisRF7e7aFNp

## Provare il gioco sul telefono

Ogni modifica caricata sul ramo `main` crea in automatico l'APK su GitHub (scheda **Actions**). L'APK viene pubblicato nella release **Anteprima Android**: aprila dal telefono, scarica `turbolab-debug.apk` e installalo.

## Provare il gioco sul PC

Apri `project.godot` con Godot 4.7 e premi F5.

## Comandi

| Azione | Telefono | Tastiera |
| --- | --- | --- |
| Spinta | SPINTA | D o freccia destra |
| Frena | FRENA | A o freccia sinistra |
| Cambio corsia | CORSIA (vicino alla zona di cambio) | Q / E |
| Tifo, carica la mossa | TIFO! | Spazio |
| Mossa speciale | MOSSA | Invio |

## Struttura

- `scripts/game.gd`: catalogo pezzi, statistiche, salvataggio
- `scripts/workshop.gd`, `scripts/car_model.gd`: officina 3D
- `scripts/track.gd`: pista a tre corsie
- `scripts/race_car.gd`: fisica della macchina e cervello dei bot
- `scripts/race.gd`: gara, comandi touch, classifica
