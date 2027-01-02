<p align="center"><img src="docs/icon.png" width="96" alt="Sanad"></p>
<h1 align="center">Sanad · سند</h1>
<p align="center"><b>AI agents that answer with sources, on your own computer.</b><br>In Arabic and English. Free, and no account is needed.</p>

![The Sanad app after it checked a message: each claim is true, false or not confirmed, with a link to its source.](docs/answer.png)

<p>
<img src="docs/reading.png" width="49%" alt="Sanad reads eight pages, one by one">
<img src="docs/arabic.png" width="49%" alt="The app in Arabic, in the dark">
</p>

- **Ask** a question, or paste a claim. Sanad reads pages from the web one by one and compares them. If they don't agree, it searches again.
- **Check the claims** in a message, a link, a PDF, a Word file or a photo. Each one gets its own verdict: true, false or not confirmed.
- **Summarize** the same things, or ask about them.
- **Today's news:** one button, and you get the main stories from Sabq and Ajel in their own words.
- **Weather:** ask about any city. Plain code reads the forecast, so the numbers can't be made up.
- **Report:** ask for a report, and three agents search and read while one writes.
- **Ask more** under any answer, and Sanad knows what you mean.
- **From any app:** select some words, right-click, then Services, then Ask Sanad.

Every line links to its source. Old news that comes back as new gets its date.

## Install

### Mac

You need an Apple chip (M1 or newer), macOS 14, 8 GB of memory and 4 GB of free space. Paste this in **Terminal**:

```bash
curl -fsSL https://raw.githubusercontent.com/yzdvai/Sanad-App/main/install.sh | sh
```

Sanad opens. Press the button there to download the AI model once (2.6 GB). Nothing else is needed: no account, no key and no other app.

### Headless: Linux, or Windows with WSL

No screen is needed. You need a 64-bit Intel or AMD computer from 2013 or later, with 8 GB of memory. Paste the same line:

```bash
curl -fsSL https://raw.githubusercontent.com/yzdvai/Sanad-App/main/install.sh | sh
```

Then open a new terminal and ask. The first question downloads the AI model.

```bash
sanad "Is Jeddah Tower the tallest building in the world?"
sanad check message.txt
```

The command `sanad` works on a Mac too. `sanad help` shows the rest. On Linux it reads text files only, and an answer takes a minute or two.

### Recommended for the demo: Sanad 8B

**Sanad 8B is our own model, and the one we recommend for the demo:** [yahya-ai10/sanad-qwen3-8b-sft](https://huggingface.co/yahya-ai10/sanad-qwen3-8b-sft). It is [Qwen3-8B](https://huggingface.co/Qwen/Qwen3-8B), fine-tuned with SFT and LoRA on 322 reviewed Saudi fact-check investigations.

- **Results:** on 135 test claims it never saw, it gave a verdict on 75, and 69 of those were right (92%). For the other 60 it said "not enough evidence". 74 of its 75 links came from its own search results. It was the best of all our runs.
- **Needs:** a Mac with 16 GB of memory.
- **Use it:** download it in Sanad's Settings (5 GB).

The ready file is in [yahya-ai10/sanad-qwen3-8b-GGUF](https://huggingface.co/yahya-ai10/sanad-qwen3-8b-GGUF). Training details and limits are on the [model card](https://huggingface.co/yahya-ai10/sanad-qwen3-8b-sft).

## How it works

```mermaid
flowchart LR
    Q[Question, link or file] --> R[Understand] --> S[Search in Arabic and English] --> N[Read each page by itself] --> C{Do the sites agree?}
    C -->|not yet| S
    C -->|yes| W[Write] --> K{Check}
    K -->|problem| W
    K --> A[Answer with sources]
```

Each box is one small job, so a small model can do it. Plain code, not AI, decides whether the sites agree. It knows that "24 June 2018", "٢٤ حزيران" and "10/10/1439" are one day. When some sites say yes and others say no, they are put side by side to see if they really disagree, and the answer tells you how many do. Before Sanad says "true", it looks once more at whether the lines prove it. **Check** is plain code too. It looks for wrong numbers, names and dates, and sends the answer back once to be fixed.

The AI model is Gemma 4 E2B. [llama.cpp](https://github.com/ggml-org/llama.cpp) runs it, in a small process that ends when it isn't needed, so its memory goes back to your Mac. The agents are in [`Sources/Agents`](Sources/Agents), one file for each step. The Mac app is in [`Sources/App`](Sources/App).

## Good to know

- **Sanad can be wrong.** Open the sources before you share anything.
- **What leaves your computer:** your question or search words made from it, links that you paste, place names for the weather, and the claims that you ask it to check, also those from a file or photo. They go to [Parallel](https://parallel.ai), which searches the web without an account and [may use what it gets to train its AI](https://parallel.ai/customer-terms), and to Sabq, Ajel, Wikipedia, Open-Meteo or MET Norway. The AI, your files, your voice and your history stay with you.
- **More sources:** make a free key at [tavily.com](https://app.tavily.com) and paste it in Settings, or run `sanad key`. Then your search words go to Tavily too.
- **Not tested yet:** WSL.
- **Update:** paste the install line again.
- **Remove:** delete Sanad from the Applications folder in your home folder, and `~/.local/bin/sanad`. On Linux, delete `~/.local/bin/sanad` and `~/.local/share/sanad`.
- **Build it yourself:** `bash build.sh`. The first time, it builds llama.cpp too.

## بالعربية

سند وكلاء ذكاء اصطناعي يعملون على جهازك، ويجيبون بالمصادر. اسأل سؤالًا، أو اطلب تقريرًا، أو أضف ملفًا أو صورة أو رابطًا، أو تحقق من كل ما في رسالة وصلتك، أو اقرأ أخبار اليوم بضغطة واحدة. للتثبيت، الصق السطر أعلاه في Terminal. للعرض ننصح بنموذجنا [سند 8B](https://huggingface.co/yahya-ai10/sanad-qwen3-8b-sft)، المدرَّب على تحقيقات سعودية، ويحتاج جهازًا بذاكرة 16 GB. قد يخطئ سند، فافتح المصادر قبل أن تنشر شيئًا.

## Made by

[Yazeed](https://github.com/yzdvai), [Yahya](https://github.com/iYm10), [Abdulrahman](https://github.com/Abdulrahman1101) and [Salman](https://github.com/salshehri11).

[MIT licence](LICENSE). Weather data: [MET Norway](https://www.met.no/en) and [Open-Meteo](https://open-meteo.com), CC BY 4.0. AI engine: [llama.cpp](https://github.com/ggml-org/llama.cpp), MIT. Letters: IBM Plex, [its own licence](Fonts/LICENSE.txt). The pictures show sample answers.
