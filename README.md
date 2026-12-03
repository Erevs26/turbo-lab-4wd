# TURBO RIAL

Gioco per Android (poi iOS) in cui costruisci una mini auto 4WD pezzo per pezzo e la porti in gara contro bot e altri giocatori. Fatto con Godot 4.7.

Documento di progetto: https://claude.ai/artifact/CgU2tKXxwfZisRF7e7aFNp

## Provare il gioco sul telefono

Ogni modifica caricata sul ramo `main` crea in automatico l'APK su GitHub (scheda **Actions**). L'APK viene pubblicato nella release **Anteprima Android**: aprila dal telefono, scarica `turbolab-debug.apk` e installalo.

## Provare il gioco sul PC

Apri `project.godot` con Godot 4.7 e premi F5.

La grafica usa il renderer Forward+ sul PC e Mobile sul telefono (ombre morbide, occlusione ambientale, riflessi, bagliori).
Foto di prova di una scena: `godot --path . res://scenes/garage.tscn -- --shot=C:/foto.png --shot-delay=4` (nel garage anche `--station=paint` o `--station=tires`).

## Modelli 3D delle macchine (Blender)

Carrozzerie, telai, ruote, rullini e alettoni sono modelli realistici in `models/` (file `.glb`), generati da Blender 4.5 con uno script. Anche le attrezzature del garage (`models/garage/`: ponte, cabina di verniciatura, smontagomme, equilibratrice, compressore, cric, banco, cassettiera, scaffali...) vengono da lì, in scala reale rispetto alla macchina (1 unità = 3 m); si rigenerano con il filtro `garage` (o `garage_lift`, `garage_booth`...).

1. `godot --headless -s res://tools/export_specs.gd -- tools/blender/specs.json` esporta le misure dal catalogo
2. `blender --background --factory-startup --python tools/blender/make_models.py -- tools/blender/specs.json models [filtro]` crea i modelli (filtro facoltativo, es. `bo_` per le sole carrozzerie)
3. `blender --background --factory-startup --python tools/blender/preview.py -- anteprima.png models/bodies/bo_wedge.glb` fa una foto di controllo

Ogni modello ha le ombre dei dettagli "cotte" nei colori dei vertici (niente texture, leggero per i telefoni: circa 33.000 triangoli per macchina, che Godot riduce da solo con la distanza). I materiali hanno nomi fissi (`paint`, `glass`, `trim`, `rim`, ...) che il gioco sostituisce con vernice, finitura e colori scelti. Un modello fatto a mano da un artista può prendere il posto di uno generato: basta lo stesso nome di file e gli stessi nomi dei materiali. I pezzi senza modello (motori, schede, pile) usano ancora quelli costruiti dal codice e sotto una carrozzeria piena non si disegnano.

Mastro Volt, il meccanico 3D (`models/mechanic/mastro_volt.glb`, con scheletro e animazioni idle, talk, wave, point, present, sad, happy, think, walk, thumbs) ha uno script a parte: `blender --background --factory-startup --python tools/blender/make_mechanic.py -- models/mechanic/mastro_volt.glb [cartella_foto]` (con la cartella fa anche le foto di controllo di ogni animazione). Un modello fatto a mano può sostituirlo: stesso file, stessi nomi di ossa e animazioni.

Filtri utili dello script: `bo_` carrozzerie, `ch_` telai, `garage` attrezzature del garage, `banco` attrezzi del banco dell'officina (`models/bench/`). Le carrozzerie sono superfici scolpite per linee longitudinali (tabella `DESIGNS`), circa 16.000 triangoli l'una. Le grafiche stampate (strisce e numero) sono SVG in `scripts/look.gd` e si spengono in cabina di verniciatura con "Grafica di serie".

Per cambiare schermata si usa `Game.go(percorso)`: la dissolvenza copre il caricamento e il primo fotogramma nero delle viste 3D.

## Comandi

| Azione | Telefono | Tastiera |
| --- | --- | --- |
| Turbo (acceleratore) | TURBO (frecce) | D o freccia destra |
| Frena | FRENO (disco) | A o freccia sinistra |
| Cambio corsia | scorri il dito ◄ ► (zone di cambio, varchi nel muro; in volo sposta la macchina contro il vento) | Q / E |
| Tifo, carica la mossa | CARICA (megafono) | Spazio |
| Mossa speciale | simbolo dello stile, si accende quando è carica | Invio |

## Struttura

- `scripts/catalog.gd`: telai con i punti di aggancio e pezzi con schede tecniche
- `scripts/build_logic.gd`: montaggio, baricentro, fisica e controllo del circuito
- `scripts/guide.gd`: manuale passo per passo (livelli Apprendista, Tecnico, Ingegnere)
- `scripts/workshop.gd`: officina (montaggio, carrozzeria, analisi); i cavi si collegano da soli
- `scripts/analysis_view.gd`: strumenti di analisi e banco a rulli
- `scripts/mechanic.gd`: Mastro Volt, il meccanico: consigli sui pezzi che non vanno d'accordo e commento dopo la gara
- `scripts/mech_buddy.gd`: Mastro Volt a figura intera con il fumetto (il modello 3D se c'è, altrimenti disegnato)
- `scripts/mechanic3d.gd`: Mastro Volt 3D nelle scene (animazioni, cammina fino a un punto, si gira)
- `scripts/tutorial_overlay.gd`: tutorial a passi: velo scuro con un buco su quello che si spiega, fumetto, AVANTI, "Salta tutorial" (prove: `-- --tut-at=N`)
- `scripts/garage_tutorial.gd`: tutorial (`Game.tut_step`): garage abbandonato e giro delle postazioni, regalo del PC e spiegazione del negozio, prima macchina in officina, pista di prova (`race.gd`, modalità "tutorial": 2 giri, comandi spiegati prima del via; prove: `-- --tutorial`), e alla fine nel menu Torneo (livello 10), Partite amichevoli (livello 5) e profilo
- `scripts/seasons.gd`: stagioni mensili del Torneo: a fine mese il trofeo del grado raggiunto va nella bacheca del profilo (`scripts/profile_screen.gd`: livello, vittorie, gare, podi, trofei di stagione)
- `scripts/part_info.gd`: spiegazioni semplici dei pezzi (pallini da 1 a 5)
- `scripts/sfx.gd`: suoni sintetizzati al volo (officina; in gara il motorino che fischia con i giri, spazzole, ingranaggi sotto sforzo, gomme su asfalto, sabbia e ghiaccio, freni, avversari vicini, pubblico, botte, salti e schianti)
- `tools/buddy_preview.gd`: anteprima delle pose di Mastro Volt
- `scripts/mesh_kit.gd`, `scripts/part_models.gd`: modelli 3D generati dal codice
- `scripts/body_shape.gd`: carrozzerie a guscio con parafanghi e passaruota
- `scripts/track.gd`, `scripts/race_car.gd`, `scripts/race.gd`: gara (simulazione). Senza TURBO la macchina rallenta fino alla velocità di crociera; sulla pista ci sono smistatori (la corsia di un lato passa sopra le altre), bivi (una corsia fa un'altra strada per circa 3 secondi), ghiaccio, sabbia, frecce turbo, dossi e parabolica. Varchi nel muro tra due corsie (pochi, a caso a ogni gara): si passa scorrendo il dito sulle strisce verdi e bianche, se si sbaglia si sbatte, si torna un po' indietro e per mezzo secondo si è trasparenti. Rampe di lancio: veloci si vola, il vento della pista (meteo in `tracks.gd`) sposta la macchina e lo scorrimento del dito la corregge; tenendo TURBO in volo si arriva sulla pista in alto (frecce turbo, niente muri tra le corsie). Peso e freno contano: frenata (pezzo freno, scheda, gomme, peso), velocità servita su ponti e giri della morte, spinte negli urti
- `scripts/race_view3d.gd`: pista 3D, ambiente all'aperto e telecamera da dietro
- `scripts/bench_scene.gd`: banco da lavoro 3D dell'officina
- `scripts/tracks.gd`: le 5 piste (tracciati e ambientazioni); ognuna ha 2-3 cose che solo lei ha
- `scripts/main_menu.gd`: menu a cubotti (Storia, Garage, Torneo, Partite amichevoli) con la macchina scelta che arriva nello showroom
- `scripts/story.gd`, `scripts/cup.gd`, `scripts/modes.gd`: modalità Storia (5 capitoli) e Torneo (coppe di 3 gare a punti)
- `scripts/garage.gd`: garage visto dall'alto; la macchina entra dal portone e si ferma sul ponte. Si tocca la macchina per i componenti, la cabina per vernice e livrea (adesivi messi dove si vuole), il gommista per cambiare mescola; nei parcheggi le altre 2 macchine
- `scripts/garage_props.gd`: pianta del garage in scala reale, pavimento e pareti (shader) e posizione delle attrezzature
- `scripts/look.gd`: finiture della vernice, adesivi della livrea (disegni SVG proiettati sulla scocca) e ritocchi della luce
- `scripts/car_fx.gd`: animazioni della macchina (ruote che girano, assetto molleggiato, fiamme del turbo, fumo delle gomme, luci di stop)
- `scripts/race_hud.gd`: pulsanti con simboli, cruscotto in km/h, giri e mappa della gara (con bivi e smistatori)
- `scripts/track_select.gd`: scelta della pista o pista a sorpresa
- `scripts/music.gd` e `audio/race_music.wav`: musica della gara (generata da `tools/make_music.gd`)
- `tools/check_tracks.gd`: controlla ogni pista (si chiude, è lunga abbastanza, incroci, ponti, gallerie e giri della morte al posto giusto); con `-- --png=cartella` disegna le piste
- `tools/test_race.gd`: prove della fisica di gara (muri e cambio corsia, stabilità, giro della morte e ponti troppo lenti o troppo veloci, spinta, smistatore, bivio, sabbia, ghiaccio)
- `tools/check_scenery.tscn`: controlla che nessun oggetto dello scenario stia sulla strada (serve la grafica: `godot --path . --resolution 320x200 res://tools/check_scenery.tscn`)
- `tools/check_garage.gd`: simula i tragitti del garage e segnala urti o macchine storte
- `tools/stress_workshop.gd`: monta ogni pezzo in ogni aggancio su tutti i telai (sovrascrive il salvataggio: usarlo con una cartella dati a parte)
- `tools/test_build.gd`: test automatico di montaggio e circuito
