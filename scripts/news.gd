extends RefCounted
## Novità del gioco, versione per versione (le più recenti in alto): le mostra il megafono del menu.
## Tipi: "nuovo" (aggiunto), "meglio" (migliorato), "fix" (corretto), "via" (tolto).
## A ogni aggiornamento: nuova voce in cima e stessa versione in export_presets.cfg.

const VERSION := "0.14.0"

const NEWS := [
	{"v": "0.14.0", "date": "4 dicembre 2026", "items": [
		["nuovo", "Il megafono nel menu: qui trovi tutte le novità e le correzioni di ogni versione."],
		["nuovo", "Nuovo titolo TURBO RIAL nel menu, con le fiamme che salgono dalle lettere."],
		["meglio", "Mastro Volt rifatto: proporzioni più realistiche, salopette con cuciture, mani con le dita e animazioni più morbide e naturali."],
		["meglio", "Avversari su misura: si regolano sulla forza della tua macchina e sul tuo livello, e crescono capitolo dopo capitolo."],
		["meglio", "Gommista: il cric alza la macchina, l'avvitatore si appoggia al mozzo e svita, la ruota esce lungo il suo asse; le nuove entrano e vengono avvitate una alla volta."],
		["meglio", "Garage: puoi toccare subito i pulsanti, senza aspettare che la macchina entri dal portone."],
		["fix", "Le liste (negozio, PC del garage, officina) ora scorrono trascinando il dito anche sopra le schede."],
		["fix", "Dal garage, VAI IN GARA porta alla Storia (o al Torneo) e le piste si aprono solo andando avanti nei capitoli."],
		["fix", "Le macchine non escono più dai muri delle piste."],
		["fix", "Spariti i pali che spuntavano in mezzo ai giri della morte."],
		["via", "Tolto il pulsante CARICA (il tifo): la mossa speciale si carica da sola mentre corri."],
	]},
	{"v": "0.13.0", "date": "3 dicembre 2026", "items": [
		["nuovo", "Il gioco si chiama TURBO RIAL, con una nuova icona."],
		["nuovo", "Mastro Volt in 3D con le sue animazioni, anche nei fumetti dell'officina e di fine gara."],
		["nuovo", "Tutorial: garage abbandonato, regalo del PC, prima macchina col manuale e pista di prova di 2 giri."],
		["nuovo", "Stagioni mensili del Torneo con il trofeo del grado raggiunto nel profilo."],
		["nuovo", "Profilo con vittorie, podi, trofei di stagione e record per pista."],
		["nuovo", "Freni (spugna, piastra, doppio in carbonio) e peso che conta su ponti, giri della morte e vento."],
		["nuovo", "Varchi nel muro, rampe di lancio, meteo che sposta la macchina in volo e pista in alto."],
		["meglio", "Suoni nuovi: motorino, ingranaggi, gomme, freni, pubblico, botte e atterraggi."],
	]},
	{"v": "0.12.0", "date": "3 dicembre 2026", "items": [
		["nuovo", "Nuova grafica di gara: pulsanti con simboli, cruscotto in km/h, giri con i tempi e minimappa con bivi e smistatori."],
		["meglio", "La musica si regola dalle Impostazioni, non più in gara."],
	]},
	{"v": "0.11.0", "date": "3 dicembre 2026", "items": [
		["nuovo", "Ogni pista ha cose solo sue: parabolica, salto lungo, tornante ghiacciato, ricciolo, doppio giro della morte."],
		["nuovo", "Smistatori e bivi: una corsia passa sopra le altre o fa un'altra strada."],
		["meglio", "Senza TURBO la macchina rallenta fino alla velocità di crociera; rumore del motore e dei freni."],
	]},
	{"v": "0.10.0", "date": "3 dicembre 2026", "items": [
		["nuovo", "Piste 3 volte più lunghe con ponti, gallerie, incroci e giri della morte."],
		["nuovo", "Garage dall'alto, menu a cubotti, Storia e Torneo, modelli 3D realistici."],
		["meglio", "Fisica nuova: salite, discese e slancio; cambio corsia col dito in ogni momento."],
	]},
	{"v": "0.1 – 0.9", "date": "30 novembre – 1 dicembre 2026", "items": [
		["nuovo", "Officina pezzo per pezzo con cablaggio, analisi e manuale guidato; prima pista 3D contro 3 avversari."],
		["nuovo", "Mastro Volt, il meccanico che dà consigli; garage con 3 macchine e 5 piste con ambientazioni."],
	]},
]

const KINDS := {
	"nuovo": ["NUOVO", Color("2ecc71")],
	"meglio": ["MIGLIORATO", Color("3aa0ff")],
	"fix": ["CORRETTO", Color("ff8a1f")],
	"via": ["TOLTO", Color("9aa5b1")],
}


## C'è qualcosa che il giocatore non ha ancora letto?
static func unread() -> bool:
	return Game.news_seen != VERSION
