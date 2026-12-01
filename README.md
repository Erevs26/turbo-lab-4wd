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

- `scripts/catalog.gd`: telai con i punti di aggancio e pezzi con schede tecniche
- `scripts/build_logic.gd`: montaggio, baricentro, fisica e controllo del circuito
- `scripts/guide.gd`: manuale passo per passo (livelli Apprendista, Tecnico, Ingegnere)
- `scripts/workshop.gd`: officina (montaggio, carrozzeria, analisi); i cavi si collegano da soli
- `scripts/analysis_view.gd`: strumenti di analisi e banco a rulli
- `scripts/mechanic.gd`: Mastro Volt, il meccanico: consigli sui pezzi che non vanno d'accordo e commento dopo la gara
- `scripts/mech_buddy.gd`: Mastro Volt a figura intera, disegnato e animato, con il fumetto
- `scripts/part_info.gd`: spiegazioni semplici dei pezzi (pallini da 1 a 5)
- `scripts/sfx.gd`: suoni dell'officina sintetizzati al volo (clic, avvitatore, ronzio del motore sul rullo)
- `tools/buddy_preview.gd`: anteprima delle pose di Mastro Volt
- `scripts/mesh_kit.gd`, `scripts/part_models.gd`: modelli 3D generati dal codice
- `scripts/body_shape.gd`: carrozzerie a guscio con parafanghi e passaruota
- `scripts/track.gd`, `scripts/race_car.gd`, `scripts/race.gd`: gara (simulazione)
- `scripts/race_view3d.gd`: pista 3D, ambiente all'aperto e telecamera da dietro
- `scripts/bench_scene.gd`: banco da lavoro 3D dell'officina
- `scripts/tracks.gd`: le 5 piste (tracciati e ambientazioni)
- `scripts/garage.gd`: garage con 3 macchine, scelta di quella in gara e "ricomincia da capo"
- `scripts/track_select.gd`: scelta della pista o pista a sorpresa
- `scripts/music.gd` e `audio/race_music.wav`: musica della gara (generata da `tools/make_music.gd`)
- `tools/check_tracks.gd`: controlla che ogni pista si chiuda e non si incroci
- `tools/test_build.gd`: test automatico di montaggio e circuito
