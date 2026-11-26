# Bordschemacontrole - 29 oktober 2026

## Vastgesteld

- Foto IMG_6882.jpeg: op de achterkant staat REV3.0.
- Foto IMG_6881.jpeg: de bovenste linker RJ45 heeft het opschrift PL ETH.
  De onderste linker RJ45 (met QR-sticker) is PS ETH. Deze richtingen gelden
  uitsluitend voor de aangeleverde foto.
- Aangeleverd schema: C:\Users\barts\Downloads\Z7-NANO_R21.pdf, 15 pagina's.
  De bekeken titelblokken op pagina 5 en 11 vermelden rev 2.0, datum 27 juli 2023.
- Pagina 11, kop PL ETHERNET: U30 = RTL8211F, J9 = RJ45, 25MHz-kristal Y5,
  RGMII I/O = 3,3 V, PHY-adres 001, RX/TX-delay-straps ingeschakeld.
  Het titelblok zegt ten onrechte PS ETHERNET; de paginakop en ETH2-netten
  identificeren dit als de PL-interface.
- Pagina 5 verbindt ETH2 met PL-bank 35 (3,3 V). PHY-reset loopt via GPIO2_17P
  en serieweerstand R146 (33 ohm). Dit net is ook op de uitbreidingsconnector aanwezig.

## Pinmapping uitsluitend uit het R21-bestand

| Signaal | FPGA-ball |
|---|---|
| ETH2_RXCK | K17 |
| ETH2_RXCTL | K18 |
| ETH2_RXD0 | J14 |
| ETH2_RXD1 | K14 |
| ETH2_RXD2 | M18 |
| ETH2_RXD3 | M17 |
| ETH2_TXCK | L14 |
| ETH2_TXCTL | N16 |
| ETH2_TXD0 | M14 |
| ETH2_TXD1 | L15 |
| ETH2_TXD2 | M15 |
| ETH2_TXD3 | N15 |
| ETH2_MDC | G14 |
| ETH2_MDIO | J15 |
| ETH2_nRST via GPIO2_17P | L19 |
| PL_CLK_50M | N18 |
| GPIO1_17N / D3 volgens handleiding | R14 |

De aansluitingen zijn visueel gevolgd op gerenderde pagina's 5 en 11; niet
afgeleid uit de volgorde van PDF-tekstextractie.

## Bevestiging gebruiker, 29 oktober 2026

De gebruiker heeft na navraag gemeld: "Ik heb het gevraagd en de aansluitingen
zijn gelijk." Daarmee gebruiken we de bovenstaande R21-pinindeling voor het
REV3.0-bord. Dit is een door de gebruiker doorgegeven bevestiging, geen nieuw
door ons ingezien REV3.0-schema. De RTL8211F-configuratie volgt het aangeleverde
schema; chipidentiteit en elektrische werking zijn nog niet op hardware gemeten.

## Historie van de eerdere onzekerheid

Voor de bevestiging waren de mapping, PHY-type en straps van REV3.0 niet bevestigd. Overeenkomstige
connectornamen of fysieke plaatsing bewijzen geen identieke verbindingen onder
de FPGA. De PL-PHY-markering op de foto is niet goed genoeg leesbaar om het
chiptype afzonderlijk te bevestigen.

De door de gebruiker verstrekte officiële handleiding en de bestandsboom van
MicroPhase/fpga-docs op branch master zijn gecontroleerd. Daar is
`schematic/Z7-NANO_R21.pdf` gevonden, maar geen Z7-Nano REV3.0-schema of verklaring
dat de Ethernet-pinout ongewijzigd is. Zoekresultaten voor R30 van andere borden
zijn geen bewijs voor de Z7-Nano.

Bronnen:
- https://github.com/MicroPhase/fpga-docs/blob/master/source/DEV_BOARD/Z7-NANO/Z7-NANO_Reference_Manual.md
- https://github.com/MicroPhase/fpga-docs/blob/master/schematic/Z7-NANO_R21.pdf

Destijds gevraagde bevestiging van MicroPhase of verkoper (de gebruiker heeft
inmiddels gemeld dat de aansluitingen gelijk zijn):

> Is Z7-Nano PCB REV3.0 pin-compatible with Z7-NANO_R21.pdf for the PL Ethernet
> interface? Please confirm the U30 PHY model, ETH2 FPGA pin mapping, 3.3 V RGMII
> I/O, PHY address, RX/TX delay straps, 50 MHz PL clock and D3 LED mapping, or
> provide the REV3.0 schematic / reference XDC.

Dit is een vraagtekst voor de gebruiker, niet namens de gebruiker verstuurd.
