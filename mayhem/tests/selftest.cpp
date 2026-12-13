// Known-answer self-test for the parsers the fuzz targets exercise (Gto binary/text, LUT, CDL).
// It writes known files into the scratch directory given as argv[1], reads them back through
// the same public entry points the harnesses call, and prints what was parsed; mayhem/test.sh
// diffs that output against the expected values.
#include <CDL/cdl_utils.h>
#include <Gto/RawData.h>
#include <Gto/Reader.h>
#include <Gto/Writer.h>
#include <LUT/ReadLUT.h>
#include <TwkFB/FrameBuffer.h>
#include <TwkFB/IO.h>
#include <IOcin/IOcin.h>
#include <IOdpx/IOdpx.h>
#include <IOtarga/IOtarga.h>
#include <TwkContainer/GTOReader.h>
#include <TwkContainer/PropertyContainer.h>
#include <cstdio>
#include <exception>
#include <fstream>
#include <iostream>
#include <string>

using namespace std;

static void writeGto(const string& path, Gto::Writer::FileType type)
{
    static float fdata[] = {1, 2, 3, 4, 5, 6, 7, 8, 9, 10};
    static int idata[] = {10, 20, 30, 40, 50, 60, 70, 80, 90, 100};
    Gto::Writer w;
    w.open(path.c_str(), type);
    w.intern("hello");
    w.beginObject("shape", "polygon", 2);
    w.beginComponent("points");
    w.property("position", Gto::Float, 10);
    w.property("ids", Gto::Int, 10);
    w.endComponent();
    w.endObject();
    w.beginData();
    w.propertyData(fdata);
    w.propertyData(idata);
    w.endData();
    w.close();
}

static void dumpGto(const char* label, const string& path, unsigned int mode)
{
    Gto::RawDataBaseReader r(mode);
    bool ok = r.open(path.c_str());
    cout << label << " open=" << ok;
    for (auto* o : r.dataBase()->objects)
    {
        cout << " object=" << o->name << ":" << o->protocol << ":" << o->protocolVersion;
        for (auto* c : o->components)
            for (auto* p : c->properties)
            {
                double sum = 0;
                for (size_t i = 0; i < p->size; i++)
                    sum += p->type == Gto::Float ? p->floatData[i] : p->int32Data[i];
                cout << " " << c->name << "." << p->name << "[" << p->size << "]sum=" << sum;
            }
    }
    cout << endl;
}

// Write a known 4x2 RGB image with the reader's own writer, read it back through
// getImageInfo + readImages (what the fuzz targets call), and print what came back.
static void imageRoundTrip(const char* label, const TwkFB::FrameBufferIO& io, const string& path)
{
    try
    {
        unsigned char px[4 * 2 * 3];
        for (int i = 0; i < 24; i++)
            px[i] = (unsigned char)(i * 10);
        TwkFB::FrameBuffer fb(4, 2, 3, TwkFB::FrameBuffer::UCHAR, px);
        io.writeImage(fb, path, TwkFB::FrameBufferIO::WriteRequest());
        TwkFB::FBInfo info;
        io.getImageInfo(path, info);
        TwkFB::FrameBufferIO::FrameBufferVector fbs;
        io.readImages(fbs, path, TwkFB::FrameBufferIO::ReadRequest());
        cout << label << " info=" << info.width << "x" << info.height << "x" << info.numChannels << " n=" << fbs.size();
        for (auto* f : fbs)
        {
            double sum = 0;
            for (const TwkFB::FrameBuffer* p = f; p; p = p->nextPlane())
            {
                cout << " plane=" << p->width() << "x" << p->height() << "x" << p->numChannels() << ":" << p->dataType();
                if (p->dataType() == TwkFB::FrameBuffer::UCHAR)
                    for (size_t i = 0; i < p->allocSize(); i++)
                        sum += p->pixels<unsigned char>()[i];
                else if (p->dataType() == TwkFB::FrameBuffer::USHORT)
                    for (size_t i = 0; i < p->allocSize() / 2; i++)
                        sum += p->pixels<unsigned short>()[i] >> 8;
                else if (p->dataType() == TwkFB::FrameBuffer::FLOAT)
                    for (size_t i = 0; i < p->allocSize() / 4; i++)
                        sum += (int)(p->pixels<float>()[i] * 255.0f + 0.5f);
            }
            cout << " sum=" << sum;
            delete f;
        }
        cout << endl;
    }
    catch (const exception& e)
    {
        cout << label << " exception " << e.what() << endl;
    }
}

int main(int argc, char** argv)
{
    if (argc < 2)
    {
        cerr << "usage: openrv_selftest <scratch dir>" << endl;
        return 2;
    }
    string dir = argv[1];

    // Gto: compressed binary, plain binary and text
    writeGto(dir + "/t.gto", Gto::Writer::CompressedGTO);
    dumpGto("gto-compressed", dir + "/t.gto", Gto::Reader::None);
    writeGto(dir + "/b.gto", Gto::Writer::BinaryGTO);
    dumpGto("gto-binary", dir + "/b.gto", Gto::Reader::BinaryOnly);
    writeGto(dir + "/a.gto", Gto::Writer::TextGTO);
    dumpGto("gto-text", dir + "/a.gto", Gto::Reader::TextOnly);

    // TwkContainer: the text file read back as PropertyContainers
    try
    {
        TwkContainer::GTOReader reader(true);
        TwkContainer::GTOReader::Containers cs = reader.read((dir + "/a.gto").c_str());
        cout << "container n=" << cs.size();
        for (auto* c : cs)
        {
            cout << " " << c->name() << ":" << c->protocol() << ":" << c->protocolVersion();
            for (auto* comp : c->components())
                cout << " " << comp->name() << "/" << comp->properties().size();
            delete c;
        }
        cout << endl;
    }
    catch (const exception& e)
    {
        cout << "container exception " << e.what() << endl;
    }

    // LUT: a 2x2x2 .cube
    {
        ofstream f(dir + "/t.cube");
        f << "TITLE \"selftest\"\nLUT_3D_SIZE 2\n"
             "0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n0.5 0.25 0.125\n";
    }
    try
    {
        LUT::LUTData lut;
        LUT::readFile(dir + "/t.cube", lut);
        cout << "lut dims=" << lut.dimensions.size();
        for (size_t d : lut.dimensions)
            cout << "," << d;
        cout << " n=" << lut.data.size();
        if (lut.data.size() >= 3)
            cout << " last=" << lut.data[lut.data.size() - 3] << "," << lut.data[lut.data.size() - 2] << ","
                 << lut.data[lut.data.size() - 1];
        cout << endl;
    }
    catch (const exception& e)
    {
        cout << "lut exception " << e.what() << endl;
    }

    // CDL
    {
        ofstream f(dir + "/t.cdl");
        f << "<?xml version=\"1.0\"?>\n<ColorDecisionList><ColorDecision><ColorCorrection id=\"a\">"
             "<SOPNode><Slope>1.5 1.25 0.75</Slope><Offset>0.1 -0.2 0.3</Offset><Power>2 1 0.5</Power></SOPNode>"
             "<SatNode><Saturation>0.8</Saturation></SatNode></ColorCorrection></ColorDecision></ColorDecisionList>\n";
    }
    CDL::ColorCorrectionCollection cc = CDL::readCDL(dir + "/t.cdl");
    cout << "cdl n=" << cc.size();
    for (auto& c : cc)
        cout << " slope=" << c.slope.x << "," << c.slope.y << "," << c.slope.z << " offset=" << c.offset.x << ","
             << c.offset.y << "," << c.offset.z << " power=" << c.power.x << "," << c.power.y << "," << c.power.z
             << " sat=" << c.saturation;
    cout << endl;

    // in-house image readers
    imageRoundTrip("dpx", TwkFB::IOdpx(), dir + "/t.dpx");
    imageRoundTrip("cin", TwkFB::IOcin(), dir + "/t.cin");
    imageRoundTrip("tga", TwkFB::IOtarga(), dir + "/t.tga");
    return 0;
}
