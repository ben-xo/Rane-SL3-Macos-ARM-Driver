# Rane SL 3 macOS Driver (Apple Silicon and Intel)

**Looking for the Rane SL 2, SL 4, Sixty-One, Sixty-Two (and Sixty-Two Z), Sixty-Four or
Sixty-Eight?** →
[SL 2 driver][sl2] · [SL 4 driver][sl4] · [Sixty-series driver][sixty]

**¿Buscas el Rane SL 2, SL 4, Sixty-One, Sixty-Two (y Sixty-Two Z), Sixty-Four o Sixty-Eight?** →
[driver del SL 2][sl2] · [driver del SL 4][sl4] · [driver de la serie Sixty][sixty]

**Native User-Space CoreAudio Driver + Serato DJ Pro 2.5.5 Bridge (`Sl3Api.framework`) for Rane SL 3
on Modern Macs**

*Original idea & project by **pepelee (PPLEE)** — [@pepeleedj][pepelee] | Co-authored & maintained
with **Ben XO** ([@ben-xo][benxo-github], Instagram [@benxo][benxo])*

* [**⬇️ DOWNLOAD INSTALLER (.ZIP)**][zip]
* [**📋 ALL RELEASES & CHANGES**][releases]
* [**🇪🇸 LEER EN ESPAÑOL**][es] (más abajo)

---

## 🇬🇧 English

### Why does this exist?

When Apple transitioned to **Apple Silicon (M1 / M2 / M3 / M4)** and modern macOS versions, Rane and
Serato discontinued support for the legendary **Rane SL 3** DVS audio interface. Because the
official Rane driver relied on a legacy Intel Kernel Extension (`.kext`), connecting an SL 3 to a
modern Mac simply did nothing—or required dangerous workarounds like disabling macOS System
Integrity Protection (SIP).

**This project brings the Rane SL 3 back to life on all Apple Silicon (M1 or later) and Intel Macs
with modern macOS (Monterey, Ventura, Sonoma, Sequoia, and newer):**

* ✅ **Works natively with Serato DJ Pro 2.5.5.** Serato DJ Pro 2.5.5 is the last official version to
  support the SL 3. It unlocks DVS `ABS` / `REL` / `INT` modes and `THRU` control.
* ✅ **NO SIP Disable Required:** Runs 100% in user space via Apple's modern `AudioServerPlugIn`
  (CoreAudio HAL) and `IOUSBHost` frameworks, plus a custom Universal `Sl3Api.framework` user-space
  bridge. It does NOT need the Mac's security lowered (SIP / Reduced Security).
* ✅ **Includes the SL 3 Control Panel app** (in Applications, macOS 12+) and a terminal control
  utility (`sl3panel`) to show each deck's **LINE/PHONO** switch (one per deck on the SL 3),
  toggle **Thru** per deck, set the **phono sensitivity**, and change sample rates (**44.1 kHz /
  48 kHz**; 48 kHz by default, as Serato uses it).
* ✅ **Works as a 6-In / 6-Out (24-bit) CoreAudio Soundcard** in **Mixxx, Traktor, Ableton Live,
  Rekordbox, Logic Pro**, and system-wide macOS audio: channels 1–2 Aux, 3–4 Left deck, 5–6 Right
  deck.
* ✅ **Low-latency DVS engine, shared with the Rane SL 2 driver:** deep-scheduled late-write playback
  and early-read capture ([docs/SL3-AUDIO-ENGINE.md][engine]). On the SL 3 it measures an 8.5 ms DVS
  round trip at Serato's 1 ms (48-frame) buffer at 48 kHz.
* ✅ **Output volume and mute** from the menu bar and the volume keys, and per channel in Audio MIDI
  Setup.

### Install

1. [**Download `Rane-SL3-Installer-macOS-Universal.zip`**][zip] and unzip it on your Mac.
2. Open the **`Rane-SL3-Installer`** folder and double-click **`Install.command`** (or
   **`RaneSL3-macOS-Universal.pkg`**: both install exactly the same).
3. The first time, macOS blocks it, as it does any download not signed by Apple. Click **Done**,
   then open System Settings → Privacy & Security, scroll down and click **Open Anyway**. macOS may
   ask for your password or Touch ID, then asks once more: click **Open Anyway** again. (On macOS 12
   to 14, right-click the file and choose **Open** instead, then **Open** again.)
4. Approve it when macOS asks (with your Mac's password or Touch ID).
5. **Done!** The audio engine (coreaudiod) restarts by itself. No restart needed, except on an Intel
   Mac that had Rane's original driver loaded. Plug in your Rane SL 3 via USB!

If Rane's original driver is installed, the installer removes it: this driver replaces it.

### How the driver works day to day

* Download and install **Serato DJ Pro 2.5.5** from Serato's official archive.
* Connect your Rane SL 3 by USB and open **Serato DJ Pro 2.5.5**: it finds the sound card at once
  and enables the `ABS` / `REL` / `INT` and `THRU` modes on all three decks. In Serato, Left Deck is
  Deck 1, Right Deck is Deck 2 and Aux is Deck 3. On a Mac with M1 or later, the first time you open
  an Intel app such as Serato DJ Pro 2.5.5, macOS offers to install Rosetta 2 if it isn't installed
  yet.
* **Audio channels (6 inputs / 6 outputs, 24-bit, 44.1 or 48 kHz; 48 kHz by default, the rate Serato
  uses with the SL 3):**
  * Channels 1 and 2: Aux (Aux input / output)
  * Channels 3 and 4: Left Deck (left turntable / CDJ)
  * Channels 5 and 6: Right Deck (right turntable / CDJ)
* **The SL 3 Control Panel app** (in Applications) shows each deck's **LINE/PHONO** switch (each
  channel has its own physical switch on the SL 3), turns **Thru** on or off on each channel, sets
  the phono sensitivity, the output volume and the sample rate (44100 Hz / 48000 Hz), with level
  meters.
* **Output volume:** the SL 3 has no volume control of its own, so the driver provides one. It
  applies to everything the SL 3 plays, **Serato's decks included**, and macOS remembers it: if your
  decks sound quiet in Serato, check the SL 3's volume.
* **Hot plugging:** you can plug and unplug the Rane SL 3's USB at any time.
* **On an older Mac with USB 2 only** (such as a 2010 MacBook Air), heavy background work can cause
  brief input dropouts, which Serato in `REL` hears as a dropout and a small slip. Close other apps
  while you play.

### The commands in the folder

* **`Install.command`** installs the CoreAudio driver, the `Sl3Api.framework` library for Serato DJ
  Pro 2.5.5, the SL 3 Control Panel app and the `sl3panel`, `sl3dump` and `sl3flash` tools;
  **`Uninstall.command`** removes them. macOS keeps the driver's settings (the sample rate, the
  volume, the input safety offset and Serato's decks), so a later install starts with them.
* **`Control-Panel.command`** opens the SL 3 Control Panel app.
* **`Update-Firmware.command`** updates the SL 3's firmware to 2.50 (Rane's last), or recovers an
  SL 3 left with no firmware. It downloads Rane's 2.0.1f2 driver from inMusic (Rane's owner) or the
  Internet Archive, checks it is the original file, saves a copy of the current firmware and asks
  before writing. It never installs firmware older than the box's. The SL 3 Control Panel app offers
  it when it's needed.
* **`Test-Kit.command`** and **`Diagnostic-Capture.command`** are for the next section.
* **`Español`** has the install, uninstall, control-panel, firmware and test-kit commands in
  Spanish, and **`tools`** has what the commands use.

### Help to test, or report a problem

You can help by running the test kit on your SL 3. Never test before a gig.
[How to test, and what each step finds out][testing].

1. Install the driver and connect the SL 3. Keep the mixer's master, booth and headphone levels low.
2. Double-click **`Test-Kit.command`**. It checks the driver by itself, then asks a few short
   questions.
3. At the end, a zip of results appears on your Desktop. Open a new issue with the
   ["SL 3 test report"][report] form, attach the zip, and send it.

**`Diagnostic-Capture.command`** is for when something's wrong: no questions, one text file on your
Desktop to attach to a [Bug report][report]. It works before installing too.

Run one of the two, not both: the test kit's zip has the diagnostic in it. Neither keeps names,
serial numbers or personal files.

Working on the code: [CONTRIBUTING.md][contributing].

---

## 🇪🇸 Español (Instrucciones en Español)

### ¿Qué es este proyecto?

Con la llegada de los procesadores **Apple Silicon (M1 / M2 / M3 / M4)** y los nuevos sistemas
macOS, las míticas tarjetas **Rane SL 3** quedaron abandonadas porque el driver original de Rane
dependía de una extensión de kernel antigua (`.kext`) para procesadores Intel.

**Este driver devuelve a la vida tu Rane SL 3 en cualquier Mac moderno (M1 o posterior, así como
Macs Intel) con macOS Monterey, Ventura, Sonoma, Sequoia o posterior:**

* ✅ **Funciona nativamente con Serato DJ Pro 2.5.5.** Serato DJ Pro 2.5.5 es la última versión
  oficial compatible con la SL 3. Activa los modos DVS `ABS` / `REL` / `INT` y `THRU`.
* ✅ **SIN desactivar la seguridad del Mac (SIP):** Todo funciona en espacio de usuario mediante un
  plugin HAL de CoreAudio (`SL3Device.driver` sobre `IOUSBHost`) junto con un puente nativo
  Universal (`Sl3Api.framework`). NO requiere desactivar la seguridad del Mac (SIP / Reduced
  Security).
* ✅ **Incluye la app SL 3 Control Panel** (en Aplicaciones, macOS 12+) y la utilidad de control
  (`sl3panel`) para ver el selector **LINE/PHONO** de cada plato, activar/desactivar **Thru** por
  plato, ajustar la **sensibilidad phono** y elegir entre **44.1 kHz y 48 kHz** (48 kHz por
  defecto).
* ✅ **Funciona como tarjeta de sonido de 6 Entradas y 6 Salidas (24-bit)** en **Ableton Live,
  Traktor, Mixxx, Rekordbox, Logic Pro** y el audio general de macOS.
* ✅ **Motor de audio de baja latencia, compartido con el driver de la Rane SL 2** (escritura tardía
  y lectura anticipada de la captura; en la SL 3 mide 8.5 ms de ida y vuelta DVS con el búfer de
  Serato de 48 frames a 48 kHz).
* ✅ **Volumen y silencio de salida** desde la barra de menús y las teclas de volumen, y por canal en
  Configuración de Audio MIDI.

### Instalar

1. [**Descarga `Rane-SL3-Installer-macOS-Universal.zip`**][zip] y descomprímelo.
2. Abre la carpeta **`Español`**, dentro de **`Rane-SL3-Installer`**, y haz doble clic en
   **`Instalar.command`** (o abre **`RaneSL3-macOS-Universal.pkg`**, en la carpeta de arriba: ambos
   instalan exactamente lo mismo).
3. La primera vez, macOS lo bloquea, como cualquier descarga no firmada por Apple. Cierra el aviso
   sin trasladar el archivo a la Papelera, abre Ajustes del Sistema → Privacidad y seguridad, baja y
   pulsa **Abrir igualmente**. macOS puede pedirte la contraseña o Touch ID, y después pregunta otra
   vez: pulsa de nuevo **Abrir igualmente**. (En macOS 12 a 14, haz clic derecho en el archivo y
   elige **Abrir**, y otra vez **Abrir**.)
4. Apruébalo cuando macOS lo pida (con la contraseña de tu Mac o con Touch ID).
5. **¡Listo!** El motor de audio (coreaudiod) se reinicia solo. No hace falta reiniciar el Mac,
   salvo en un Mac Intel que tuviera cargado el driver original de Rane. Conecta tu Rane SL 3 por
   USB.

Si el driver original de Rane está instalado, el instalador lo quita: este driver lo sustituye.

### Cómo funciona el driver en el día a día

* Descarga e instala **Serato DJ Pro 2.5.5** desde el archivo oficial de Serato.
* Conecta tu Rane SL 3 por USB y abre **Serato DJ Pro 2.5.5**: detectará la tarjeta al instante y
  activará los modos `ABS` / `REL` / `INT` y `THRU` en los tres platos. En Serato, el Left Deck es
  el Deck 1, el Right Deck es el Deck 2 y el Aux es el Deck 3. En un Mac con M1 o posterior, si es
  la primera vez que abres una app Intel como Serato DJ Pro 2.5.5, macOS te ofrecerá instalar
  Rosetta 2 si aún no lo tenías instalado.
* **Canales de Audio (6 Entradas / 6 Salidas a 24-bit / 44.1 o 48 kHz; 48 kHz por defecto, la
  frecuencia que usa Serato con la SL 3):**
  * Canales 1 y 2: Aux (Entrada / Salida Auxiliar)
  * Canales 3 y 4: Left Deck (Plato / CDJ Izquierdo)
  * Canales 5 y 6: Right Deck (Plato / CDJ Derecho)
* **La app SL 3 Control Panel** (en Aplicaciones) muestra el selector **LINE/PHONO** de cada plato
  (cada canal tiene su propio selector físico en la SL 3), activa o desactiva **Thru** en cada
  canal, ajusta la sensibilidad phono, el volumen de salida y la frecuencia de muestreo (44100 Hz /
  48000 Hz), con medidores de nivel.
* **Volumen de salida:** la SL 3 no tiene control de volumen propio, así que lo aporta el driver.
  Afecta a todo lo que suena por la SL 3, **incluidos los platos de Serato**, y macOS lo recuerda:
  si suenan bajos en Serato, revisa el volumen de la SL 3.
* **Conexión en caliente:** puedes enchufar y desenchufar la Rane SL 3 por USB en cualquier momento.
* **En un Mac antiguo con USB 2 solamente** (como un MacBook Air de 2010), el trabajo pesado de
  fondo puede causar cortes breves en la entrada, que Serato en `REL` oye como un corte y un pequeño
  desfase. Cierra las demás apps mientras pinchas.

### Los comandos de la carpeta

En `Español`:

* **`Instalar.command`** instala el driver CoreAudio, la librería `Sl3Api.framework` para Serato DJ
  Pro 2.5.5, la app SL 3 Control Panel y las utilidades `sl3panel`, `sl3dump` y `sl3flash`;
  **`Desinstalar.command`** los elimina. macOS guarda los ajustes del driver (la frecuencia de
  muestreo, el volumen, el margen de seguridad de entrada y los decks de Serato), así que una
  instalación posterior empieza con ellos.
* **`Panel-de-Control.command`** abre la app SL 3 Control Panel.
* **`Actualizar-Firmware.command`** actualiza el firmware de la SL 3 a la versión 2.50 (la última de
  Rane), o recupera una SL 3 que ha quedado sin firmware. Descarga el driver 2.0.1f2 de Rane desde
  inMusic (la dueña de Rane) o el Internet Archive, comprueba que es el archivo original, guarda una
  copia del firmware actual y pregunta antes de escribir. Nunca instala un firmware más antiguo que
  el de la caja. La app SL 3 Control Panel lo ofrece cuando hace falta.
* **`Pruebas.command`** es para la sección siguiente.

En la carpeta de arriba están los mismos comandos en inglés, **`Diagnostic-Capture.command`** (solo
en inglés, también para la sección siguiente) y **`tools`**, con lo que usan los comandos.

### Ayudar a probarlo, o informar de un problema

Puedes ayudar ejecutando el kit de pruebas con tu SL 3. Nunca pruebes antes de una actuación.
[Cómo probarlo, y qué averigua cada paso][testing] (en inglés).

1. Instala el driver y conecta la SL 3. Mantén bajos el master, la cabina y los auriculares del
   mezclador.
2. Haz doble clic en **`Pruebas.command`**. Comprueba el driver por sí solo y después te hace unas
   preguntas cortas.
3. Al final aparece en tu Escritorio un zip con los resultados. Abre un issue nuevo con el
   formulario ["SL 3 test report"][report], adjunta el zip y envíalo.

**`Diagnostic-Capture.command`** es para cuando algo falla: sin preguntas, un archivo de texto en el
Escritorio para adjuntar a un ["Bug report"][report]. También funciona antes de instalar.

Ejecuta uno de los dos, no ambos: el zip del kit de pruebas ya incluye el diagnóstico. Ninguno de
los dos guarda nombres, números de serie ni archivos personales.

Para trabajar en el código: [CONTRIBUTING.md][contributing] (en inglés).

---

### 🙌 Créditos y Licencia / Credits & License

* **Idea original, puente Serato (`Sl3Api.framework`), utilidad `sl3panel` e instalador macOS
  Universal:** **pepelee (PPLEE)** — Instagram: [@pepeleedj][pepelee]
* **Motor de audio de baja latencia (del driver de la SL 2), controles de volumen/mute,
  `SL 3 Control Panel.app`, herramientas de firmware, pruebas de hardware y documentación del
  protocolo:** **Ben XO** — GitHub: [@ben-xo][benxo-github] · Instagram: [@benxo][benxo]
* **Colaboradores y testers / Contributors and testers:** [CREDITS.md][credits]
* **Base User-Space CoreAudio HAL Plugin (`OpenSL3`):** Basado en el proyecto open-source
  [OpenSL3][opensl3] bajo licencia [GPL-3.0-or-later][license].
* *Disclaimer:* Proyecto independiente no afiliado con Rane ni Serato. "Rane", "SL3" y "Serato" son
  marcas registradas de sus respectivos propietarios.

[sl2]: https://github.com/pepeleedj/Rane-SL2-Macos-ARM-Driver
[sl4]: https://github.com/pepeleedj/Rane-SL4-macOS-ARM-Driver
[sixty]: https://github.com/ben-xo/Rane-SL2-SL3-SL4-Sixty-macOS-ARM-Driver
[pepelee]: https://www.instagram.com/pepeleedj/
[benxo-github]: https://github.com/ben-xo
[benxo]: https://www.instagram.com/benxo/
[opensl3]: https://github.com/mrbrainz/OpenSL3
[zip]: https://github.com/pepeleedj/Rane-SL3-Macos-ARM-Driver/releases/latest/download/Rane-SL3-Installer-macOS-Universal.zip
[releases]: https://github.com/pepeleedj/Rane-SL3-Macos-ARM-Driver/releases
[es]: #-español-instrucciones-en-español
[engine]: https://github.com/pepeleedj/Rane-SL3-Macos-ARM-Driver/blob/main/docs/SL3-AUDIO-ENGINE.md
[report]: https://github.com/pepeleedj/Rane-SL3-Macos-ARM-Driver/issues/new/choose
[testing]: https://github.com/pepeleedj/Rane-SL3-Macos-ARM-Driver/blob/main/docs/COMMUNITY-TESTING.md
[contributing]: https://github.com/pepeleedj/Rane-SL3-Macos-ARM-Driver/blob/main/CONTRIBUTING.md
[credits]: https://github.com/pepeleedj/Rane-SL3-Macos-ARM-Driver/blob/main/CREDITS.md
[license]: https://github.com/pepeleedj/Rane-SL3-Macos-ARM-Driver/blob/main/LICENSE
