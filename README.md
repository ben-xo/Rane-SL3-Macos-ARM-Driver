<h1>Rane SL 3 macOS Driver (Apple Silicon and Intel)</h1>

**Looking for the Rane SL 2, SL 4, Sixty-One, Sixty-Two, Sixty-Four or Sixty-Eight?** → [SL 2 driver](https://github.com/pepeleedj/Rane-SL2-Macos-ARM-Driver) · [SL 4 driver](https://github.com/pepeleedj/Rane-SL4-macOS-ARM-Driver) · [Sixty-series driver](https://github.com/ben-xo/Rane-SL2-SL3-SL4-Sixty-macOS-ARM-Driver)

**¿Buscas el Rane SL 2, SL 4, Sixty-One, Sixty-Two, Sixty-Four o Sixty-Eight?** → [driver del SL 2](https://github.com/pepeleedj/Rane-SL2-Macos-ARM-Driver) · [driver del SL 4](https://github.com/pepeleedj/Rane-SL4-macOS-ARM-Driver) · [driver de la serie Sixty](https://github.com/ben-xo/Rane-SL2-SL3-SL4-Sixty-macOS-ARM-Driver)

<p>
  <strong>Native User-Space CoreAudio Driver + Serato DJ Pro 2.5.5 Bridge (<code>Sl3Api.framework</code>) for Rane SL3 on Modern Macs</strong><br>
  <em>Original idea & project by <strong>pepelee (PPLEE)</strong> — <a href="https://www.instagram.com/pepeleedj/">@pepeleedj</a> &nbsp;|&nbsp; Ultra-low-latency audio engine & CoreAudio architecture with <strong>Ben XO</strong> (<a href="https://github.com/ben-xo">@ben-xo</a>, Instagram <a href="https://www.instagram.com/benxo/">@benxo</a>)</em>
</p>

<p>
  <a href="https://github.com/pepeleedj/Rane-SL3-Macos-ARM-Driver/releases/latest/download/Rane-SL3-Installer-macOS-Universal.zip"><strong>⬇️ DOWNLOAD INSTALLER (.ZIP)</strong></a>
  &nbsp;|&nbsp;
  <a href="https://github.com/pepeleedj/Rane-SL3-Macos-ARM-Driver/releases/latest/download/RaneSL3-macOS-Universal.pkg"><strong>📦 DOWNLOAD .PKG DIRECTLY</strong></a>
  &nbsp;|&nbsp;
  <a href="https://github.com/pepeleedj/Rane-SL3-Macos-ARM-Driver/releases"><strong>📋 ALL RELEASES &amp; CHANGES</strong></a>
  &nbsp;|&nbsp;
  <a href="#-español-instrucciones-en-español"><strong>🇪🇸 LEER EN ESPAÑOL</strong></a>
</p>

---

## 🇬🇧 English

### Why does this exist?
When Apple transitioned to **Apple Silicon (M1 / M2 / M3 / M4)** and modern macOS versions, Rane and Serato discontinued support for the legendary **Rane SL3** DVS audio interface. Because the official Rane driver relied on a legacy Intel Kernel Extension (`.kext`), connecting an SL3 to a modern Mac simply did nothing—or required dangerous workarounds like disabling macOS System Integrity Protection (SIP).

**This project brings the Rane SL3 back to life on all Apple Silicon Macs (M1, M2, M3, M4 — Base, Pro, Max, Ultra) and modern macOS (Monterey, Ventura, Sonoma, Sequoia, and newer):**

* ✅ **Works natively with Serato DJ Pro 2.5.5.** Serato DJ Pro 2.5.5 is the last official version to support the SL 3. It unlocks DVS `ABS` / `REL` / `INT` modes and `THRU` control.
* ✅ **NO SIP Disable Required. No restart needed, except on an Intel Mac that had Rane's original driver loaded.** Runs 100% in user space via Apple's modern `AudioServerPlugIn` (CoreAudio HAL) and `IOUSBHost` frameworks, plus a custom Universal `Sl3Api.framework` user-space bridge.
* ✅ **Includes the SL 3 Control Panel app** (in Applications, macOS 12+) and a terminal control utility (`sl3panel`) to show each deck's **Phono / Line** switch (one per deck on the SL 3), toggle **Thru** per deck, set the **phono sensitivity**, and change sample rates (**44.1 kHz / 48 kHz**; 48 kHz by default, as Serato uses it).
* ✅ **Works as a 6-In / 6-Out (24-bit) CoreAudio Soundcard** in **Mixxx, Traktor, Ableton Live, Rekordbox, Logic Pro**, and system-wide macOS audio: channels 1–2 Aux, 3–4 Left deck, 5–6 Right deck.
* ✅ **Low-latency DVS engine, shared with the Rane SL 2 driver:** deep-scheduled late-write playback and early-read capture (`docs/SL3-AUDIO-ENGINE.md`). On the SL 3 it measures an 8.5 ms DVS round trip at Serato's 1 ms (48-frame) buffer at 48 kHz.
* ✅ **Output volume and mute** from the menu bar and the volume keys, and per channel in Audio MIDI Setup (the SL 3 has no volume control of its own, so the driver provides one). It applies to everything the SL 3 plays, **Serato's decks included**, and macOS remembers it: if your decks sound quiet in Serato, check the SL 3's volume.

---

### 🚀 Quick Installation (1-Click)

1. [**Download `Rane-SL3-Installer-macOS-Universal.zip`**](https://github.com/pepeleedj/Rane-SL3-Macos-ARM-Driver/releases/latest/download/Rane-SL3-Installer-macOS-Universal.zip) and unzip it on your Mac.
2. Open Terminal and clear macOS Gatekeeper quarantine on the downloaded folder (type `xattr -cr ` with a space at the end, drag the unzipped folder into Terminal, and press **Return**):
   ```bash
   xattr -cr ~/Downloads/Rane-SL3-Installer
   ```
3. Open the **`Rane-SL3-Installer`** folder: `README.txt` says which command to run. Double-click **`Install.command`** (or **`RaneSL3-macOS-Universal.pkg`**). If macOS blocks it, `README.txt`'s "IF MACOS BLOCKS IT" gives the steps.
4. Approve it when macOS asks (with your Mac's password or Touch ID).
5. **Done!** The audio engine (coreaudiod) restarts by itself. No restart needed, except on an Intel Mac that had Rane's original driver loaded. Plug in your Rane SL3 via USB!

#### Using with Serato DJ Pro 2.5.5
1. Download and install **Serato DJ Pro 2.5.5** from Serato's official archive. Serato DJ Pro 2.5.5 is the last official version to support the SL 3.
2. Connect your **Rane SL3** via USB and open Serato DJ Pro 2.5.5 (runs seamlessly via Rosetta 2 on M1/M2/M3/M4).
3. Serato will immediately recognize the SL3 and enable both decks with full DVS timecode control!

#### Audio Channels (6 In / 6 Out, 24-bit, 44.1 / 48 kHz)
* **Channels 1–2:** Aux (Aux In / Out)
* **Channels 3–4:** Left Deck (turntable / CDJ, left)
* **Channels 5–6:** Right Deck (turntable / CDJ, right)

On an older Mac with USB 2 only (no USB 3 ports, such as a 2010 MacBook Air), memory-heavy work in the background (a video export, a large copy, many browser tabs playing video) can cause brief input dropouts, which Serato in REL hears as a dropout and a small slip: close it while you play. The driver already gives the input more time there (6 ms); a longer offset doesn't help.

> ℹ️ **To help test it:** if you have an SL 3, run the test kit in the download (`Test-Kit.command`): see `docs/COMMUNITY-TESTING.md`.
> If something's wrong, run `Diagnostic-Capture.command`: no questions, one text file on your Desktop to attach to a Bug report.

Working on the code: [`CONTRIBUTING.md`](CONTRIBUTING.md).

---
---

## 🇪🇸 Español (Instrucciones en Español)

### ¿Qué es este proyecto?
Con la llegada de los procesadores **Apple Silicon (M1 / M2 / M3 / M4)** y los nuevos sistemas macOS, las míticas tarjetas **Rane SL3** quedaron abandonadas porque el driver original de Rane dependía de una extensión de kernel antigua (`.kext`) para procesadores Intel.

**Este driver devuelve a la vida tu Rane SL3 en cualquier Mac moderno (M1, M2, M3, M4 y variantes Pro, Max, Ultra):**

* ✅ **Funciona nativamente con Serato DJ Pro 2.5.5.** Serato DJ Pro 2.5.5 es la última versión oficial compatible con la SL 3. Activa los modos DVS `ABS` / `REL` / `INT` y `THRU`.
* ✅ **SIN desactivar la seguridad del Mac (SIP). No hace falta reiniciar el Mac, salvo en un Mac Intel que tuviera cargado el driver original de Rane.** Todo funciona en espacio de usuario mediante un plugin HAL de CoreAudio (`SL3Device.driver` sobre `IOUSBHost`) junto con un puente nativo Universal (`Sl3Api.framework`).
* ✅ **Incluye la app SL 3 Control Panel** (en Aplicaciones, macOS 12+) y la utilidad de control (`Español/Panel-de-Control.command` / `sl3panel`) para ver el selector **Phono / Line** de cada plato, activar/desactivar **Thru** por plato, ajustar la **sensibilidad phono** y elegir entre **44.1 kHz y 48 kHz** (48 kHz por defecto).
* ✅ **Funciona como tarjeta de sonido de 6 Entradas y 6 Salidas (24-bit)** en **Ableton Live, Traktor, Mixxx, Rekordbox, Logic Pro** y el audio general de macOS.
* ✅ **Motor de audio de baja latencia, compartido con el driver de la Rane SL 2** (escritura tardía y lectura anticipada de la captura; en la SL 3 mide 8.5 ms de ida y vuelta DVS con el búfer de Serato de 48 frames a 48 kHz).
* ✅ **Volumen y silencio de salida** desde la barra de menús y las teclas de volumen, y por canal en Configuración de Audio MIDI. Afecta a todo lo que suena por la SL 3, **incluidos los platos de Serato**: si suenan bajos en Serato, revisa el volumen de la SL 3.

---

### 🚀 Instalación Paso a Paso

Tienes dos formas de instalarlo, y ambas instalan exactamente lo mismo. **No hace falta reiniciar el Mac, salvo en un Mac Intel que tuviera cargado el driver original de Rane.**

1. [**Descarga `Rane-SL3-Installer-macOS-Universal.zip`**](https://github.com/pepeleedj/Rane-SL3-Macos-ARM-Driver/releases/latest/download/Rane-SL3-Installer-macOS-Universal.zip) y descomprímelo.
2. Si macOS bloquea los archivos descargados de Internet, abre la app Terminal y escribe: `xattr -cr ` (con un espacio al final), arrastra la carpeta descomprimida dentro de la Terminal y pulsa **Retorno**:
   ```bash
   xattr -cr ~/Downloads/Rane-SL3-Installer
   ```
3. Abre la carpeta **`Español`**, dentro de **`Rane-SL3-Installer`**: `LEEME.txt` dice qué comando ejecutar.
   **Opción A (Automática en 1 clic):** Haz doble clic en **`Instalar.command`** (si macOS lo bloquea, `LEEME.txt`, en "SI MACOS LO BLOQUEA", dice qué hacer) y apruébalo cuando macOS lo pida (con la contraseña de tu Mac o con Touch ID).
4. **Opción B (Asistente gráfico `.pkg`):** Haz doble clic en **`RaneSL3-macOS-Universal.pkg`**, en la carpeta de arriba (si macOS lo bloquea, porque no está firmado por Apple: los mismos pasos de "SI MACOS LO BLOQUEA").

#### Uso con Serato DJ Pro 2.5.5
* Instala **Serato DJ Pro 2.5.5**. Serato DJ Pro 2.5.5 es la última versión oficial compatible con la SL 3.
* Conecta tu Rane SL3 por USB y abre Serato DJ Pro 2.5.5: detectará la tarjeta al instante y activará los dos platos con control por vinilo/CDJ (DVS).

#### Canales de Audio (6 Entradas / 6 Salidas a 24-bit, 44.1 / 48 kHz)
* **Canales 1–2:** Aux (Entrada / Salida Auxiliar)
* **Canales 3–4:** Left Deck (Plato / CDJ Izquierdo)
* **Canales 5–6:** Right Deck (Plato / CDJ Derecho)

En un Mac antiguo con USB 2 solamente (sin puertos USB 3, como un MacBook Air de 2010), el trabajo de fondo que mueve mucha memoria (exportar un vídeo, copiar un archivo grande, muchas pestañas del navegador con vídeo) puede causar cortes breves en la entrada, que Serato en REL oye como un corte y un pequeño desfase: ciérralo mientras pinchas. El driver ya da más tiempo a la entrada ahí (6 ms); un margen más largo no ayuda.

> ℹ️ **Para ayudar a probarlo:** si tienes una SL 3, ejecuta el kit de pruebas de la descarga (`Español/Pruebas.command`): mira
> `docs/COMMUNITY-TESTING.md`.
> Si algo falla, ejecuta `Diagnostic-Capture.command`: sin preguntas, un archivo de texto en el Escritorio para adjuntar a un "Bug report".

Para trabajar en el código: [`CONTRIBUTING.md`](CONTRIBUTING.md).

---

### 🙌 Créditos y Licencia / Credits & License
* **Idea original, puente Serato (`Sl3Api.framework`), utilidad `sl3panel` e instalador macOS Universal:** **pepelee (PPLEE)** — Instagram: [@pepeleedj](https://www.instagram.com/pepeleedj/)
* **Motor de audio de baja latencia (del driver de la SL 2), controles de volumen/mute, `SL 3 Control Panel.app`, herramientas de firmware, pruebas de hardware y documentación del protocolo:** **Ben XO** — GitHub: [@ben-xo](https://github.com/ben-xo) · Instagram: [@benxo](https://www.instagram.com/benxo/)
* **Base User-Space CoreAudio HAL Plugin (`OpenSL3`):** Basado en el proyecto open-source [OpenSL3](https://github.com/mrbrainz/OpenSL3) bajo licencia [GPL-3.0-or-later](LICENSE).
* *Disclaimer:* Proyecto independiente no afiliado con Rane ni Serato. "Rane", "SL3" y "Serato" son marcas registradas de sus respectivos propietarios.
