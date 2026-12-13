// Fuzz the text GTO reader (flex lexer + bison grammar; the syntax of .rv session files):
// Gto::Reader::open(std::istream&, name) in TextOnly mode, through RawDataBaseReader.
#include <Gto/RawData.h>
#include <Gto/Reader.h>
#include <cstddef>
#include <cstdint>
#include <sstream>
#include <string>

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    std::istringstream in(std::string(reinterpret_cast<const char*>(data), size));
    Gto::RawDataBaseReader reader(Gto::Reader::TextOnly);
    reader.open(in, "fuzz.rv");
    return 0;
}
