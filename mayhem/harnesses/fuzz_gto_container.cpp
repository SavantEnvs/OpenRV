// Fuzz TwkContainer::GTOReader::read(std::istream&, name): the layer RV's session (.rv) loading
// uses on top of Gto, building PropertyContainers/Components/typed Properties from binary or
// text GTO (ormode 0: the reader detects the encoding).
#include <TwkContainer/GTOReader.h>
#include <TwkContainer/PropertyContainer.h>
#include <cstddef>
#include <cstdint>
#include <exception>
#include <sstream>
#include <string>

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
    std::istringstream in(std::string(reinterpret_cast<const char*>(data), size));
    TwkContainer::GTOReader reader(true);
    TwkContainer::GTOReader::Containers containers;
    try
    {
        containers = reader.read(in, "fuzz.rv");
    }
    catch (const std::exception&)
    {
        // read() reports malformed input by throwing
    }
    for (auto* c : containers)
        delete c;
    return 0;
}
