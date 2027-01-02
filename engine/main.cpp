// Sanad's AI engine: the server of llama.cpp, in a process of its own.
// The app holds the other end of this pipe. When the app is gone, so is the engine, and its memory goes back to the Mac.
#include <unistd.h>

#include <thread>

int llama_server(int argc, char ** argv);

int main(int argc, char ** argv) {
    std::thread([] {
        char c;
        while (read(0, &c, 1) > 0) {}
        _exit(0);
    }).detach();
    return llama_server(argc, argv);
}
