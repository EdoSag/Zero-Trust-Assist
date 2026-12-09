# ZT Assist Home

Lets ZT Assist on your phone use a model that runs on your own computer.
A computer runs much bigger models than a phone can hold.

The phone talks to the computer directly. Nothing goes through any server.
Every request and every piece of an answer is sealed (ChaCha20-Poly1305)
with a secret that only the computer and the paired phone hold, so nobody
else on the network can read them or use the model. Anything that is not a
paired phone is hung up on without a byte.

## Set it up

1. Install [Ollama](https://ollama.com/download) on the computer and get a
   model, for example `ollama pull gemma4:e4b`.
2. Download `zt-assist-home-windows-x64.exe` (or `zt-assist-home-linux-x64`)
   from the [latest release](https://github.com/EdoSag/Zero-Trust-Assist/releases/latest)
   and run it. Windows warns about an unknown publisher the first time
   (More info, Run anyway) and asks to allow it through the firewall: allow
   private networks.
3. The first run shows a pairing code. On the phone: ZT Assist, Settings,
   Home model, Scan the code. If the picture does not scan, paste the line
   under it instead.
4. Pick the model on the phone. Answers now say "Home" and the model's name.

Leave the window open while you want the home model. When the computer is
off or you are away, the phone's own model answers and the answer says
"Phone".

## Which model

Every model Ollama has on the computer shows up on the phone, whatever its
size. What fits depends on the graphics card's memory and the computer's
memory: a model that fits the graphics card whole is fast; a bigger one is
split by Ollama between the card and the computer's memory and is slower,
but works as long as it fits the two together.

For a computer with an 8 GB graphics card and 64 GB of memory:

- `gemma4:e4b` fits the graphics card whole. The fast choice.
- `gemma4:26b` is bigger than the card, so part of it runs from memory.
  Better answers, slower.
- `gemma4:31b` is the heaviest of the three and the slowest here.

The phone's "Try it" button shows how long the first word takes and how
fast the rest comes, so the right one is a matter of trying.

## Away from home

The pairing code holds the computer's addresses on your network. To reach
it from outside, put both devices on your own VPN (Tailscale, WireGuard)
and add the computer's address there to the code:

    zt-assist-home pair --address 100.64.0.7

then pair the phone again. Do not open the port to the internet.

## Commands

    zt-assist-home            start, and show the pairing code the first time
    zt-assist-home pair       show the pairing code again
    zt-assist-home new-key    throw the secret away: every phone must pair again

    --port <number>      the port to listen on (default 47600)
    --runner <kind>      ollama (default) or openai (llama.cpp server, LM Studio)
    --runner-url <url>   where the runner listens
    --address <ip>       an extra address to put in the pairing code
    --config <file>      where the secret is kept

The secret is kept in `%APPDATA%\zt-assist-home\config.json` on Windows and
`~/.config/zt-assist-home/config.json` on Linux. Anyone who has it, or sees
the pairing code, can use the computer's model, so clear the window after
pairing.

## What goes over the link

Only chat messages you send while the home model is switched on, and the
answers. Searching your apps and requests from other Zero-Trust apps stay
on the phone. The program keeps no log of what was asked; its window shows
only that a request came and how long it took.

## Build it yourself

    cd home
    dart pub get
    dart test
    dart compile exe bin/zt_assist_home.dart -o zt-assist-home
