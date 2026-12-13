// Fuzz the binary (and gzip-compressed) GTO reader: Gto::Reader::open(data, size, name),
// with RawDataBaseReader so every object/component/property and its data is read.
#include <Gto/RawData.h>
#include <Gto/Reader.h>
#include <cstddef>
#include <cstdint>

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    Gto::RawDataBaseReader reader(Gto::Reader::BinaryOnly);
    // RawDataBaseReader hides the buffer overload; call the base-class entry point.
    static_cast<Gto::Reader&>(reader).open(static_cast<const void*>(data), size, "fuzz.gto");
    return 0;
}
