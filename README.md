<p align="center"><img src="docs/icon.png" width="96" alt="Sanad"></p>
<h1 align="center">Sanad · سند</h1>
<p align="center"><b>AI agents that answer with sources, on your own computer.</b><br>In Arabic and English. Free, and no account is needed.</p>

![The Sanad app with an answer. Each line has a link to its source.](docs/answer.png)

<p>
<img src="docs/photo.png" width="49%" alt="A photo is added to the question">
<img src="docs/arabic.png" width="49%" alt="The app in Arabic, in the dark">
</p>

- **Ask** a question and get a short answer. Every fact links to its source.
- **Report:** three agents search and read, and one writes.
- **Read** a PDF, a Word file or a photo. Files stay on your Mac.
- **Check** a claim, or the news in a photo. Old news that comes back as new gets its date.

## Install

### Mac

You need an Apple chip (M1 or newer), macOS 14, 8 GB of memory and 6 GB of free space. Paste this in **Terminal**:

```bash
curl -fsSL https://raw.githubusercontent.com/yzdvai/Sanad-App/main/install.sh | sh
```

Sanad opens. Press the button there to download the AI model once (4.3 GB).

### Headless: Linux, or Windows with WSL

No screen is needed. You need a 64-bit Intel or AMD computer with 8 GB of memory. Paste the same line:

```bash
curl -fsSL https://raw.githubusercontent.com/yzdvai/Sanad-App/main/install.sh | sh
```

Then open a new terminal and ask. The first question downloads the AI model.

```bash
sanad "Is Jeddah Tower the tallest building in the world?"
```

The command `sanad` works on a Mac too. On Linux it reads text files only, and without a graphics card an answer can take a minute or more.

### Better answers with a free key

Without a key, Sanad only searches Wikipedia, and Sabq for Arabic news. Make a free key at [tavily.com](https://app.tavily.com), then paste it in the app's Settings, or run:

```bash
sanad key
```

### Recommended for the demo: Sanad 8B

**Sanad 8B is our own model, and the one we recommend for the demo:** [yahya-ai10/sanad-qwen3-8b-sft](https://huggingface.co/yahya-ai10/sanad-qwen3-8b-sft). It is [Qwen3-8B](https://huggingface.co/Qwen/Qwen3-8B), fine-tuned with SFT and LoRA on 322 reviewed Saudi fact-check investigations.

- **Results:** on 135 test claims it never saw, it gave a verdict on 75, and 69 of those were right (92%). For the other 60 it said "not enough evidence". 74 of its 75 links came from its own search results. It was the best of all our runs.
- **Needs:** a Mac with 16 GB of memory. It takes 5 GB in Ollama (Q4_K_M), and an answer takes about 20 to 30 seconds on an M5.
- **Use it:** download it once (5 GB), then choose it in Sanad's Settings:

```bash
ollama pull hf.co/yahya-ai10/sanad-qwen3-8b-GGUF:Q4_K_M
```

The ready file is in [yahya-ai10/sanad-qwen3-8b-GGUF](https://huggingface.co/yahya-ai10/sanad-qwen3-8b-GGUF). Training details and limits are on the [model card](https://huggingface.co/yahya-ai10/sanad-qwen3-8b-sft).

## How it works

![The agents at work: Router, Search, Facts, Write](docs/agents.png)

```mermaid
flowchart LR
    Q[Question] --> R[Router]
    R -->|fact or claim| S[Search or read the file] --> F[Facts] --> W[Write] --> C{Check}
    R -->|report| P[Plan] --> S3[3 parts: search and read] --> J[Join] --> C
    C -->|problem| W
    C --> A[Answer with sources]
```

Each box is one small job, so a small model can do it. **Check** is plain code, not AI. It looks for wrong numbers, names and dates, and sends the answer back once to be fixed.

The default model is Gemma 4 E2B, and [Ollama](https://ollama.com) runs it. For the demo we use [Sanad 8B](#recommended-for-the-demo-sanad-8b). The agents are in [`Sources/Agents`](Sources/Agents), one file for each step. The Mac app is in [`Sources/App`](Sources/App).

## Good to know

- **Sanad can be wrong.** Open the sources before you share anything.
- **What leaves your computer:** your question or search words made from it, place names for the weather, and the main sentence of a file or photo if you ask whether its news is true. They go to Tavily, Wikipedia, Sabq, Open-Meteo or MET Norway, with a link to this page so they know which app is asking. The AI, your files, your voice and your history stay with you.
- **Not tested yet:** Intel Macs and WSL.
- **Update:** paste the install line again.
- **Remove:** delete Sanad from the Applications folder in your home folder, and `~/.local/bin/sanad`. On Linux, delete `~/.local/bin/sanad` and `~/.local/share/sanad`.
- **Build it yourself:** `bash build.sh` on a Mac, or `swift build -c release` on Linux.

## بالعربية

سند وكلاء ذكاء اصطناعي يعملون على جهازك، ويجيبون بالمصادر. اسأل سؤالًا، أو اطلب تقريرًا، أو أضف ملفًا أو صورة، أو تحقق من خبر. للتثبيت، الصق السطر أعلاه في Terminal. للعرض ننصح بنموذجنا [سند 8B](https://huggingface.co/yahya-ai10/sanad-qwen3-8b-sft)، المدرَّب على تحقيقات سعودية، ويحتاج جهازًا بذاكرة 16 GB. قد يخطئ سند، فافتح المصادر قبل أن تنشر شيئًا.

## Made by

[Yazeed](https://github.com/yzdvai), [Yahya](https://github.com/iYm10), [Abdulrahman](https://github.com/Abdulrahman1101) and [Salman](https://github.com/salshehri11).

[MIT licence](LICENSE). Weather data: [MET Norway](https://www.met.no/en) and [Open-Meteo](https://open-meteo.com), CC BY 4.0. Letters: IBM Plex, [its own licence](Fonts/LICENSE.txt). The pictures show a sample answer.
