#include "../mcp/mcp_json.h"
#include <algorithm>
#include <iostream>

int main() {
  using namespace sd::mcp;
  // A full-size allowed PNG encoded as base64 fits together with its envelope.
  const std::string pixels(((5 * 1024 * 1024 + 2) / 3) * 4, 'A');
  const Json image(Json::Object{{"type", "image"}, {"mimeType", "image/png"},
                                {"data", pixels}});
  const Json response(Json::Object{
      {"jsonrpc", "2.0"}, {"id", 1},
      {"result", Json::Object{{"content", Json::Array{image}}}}});
  const auto encoded = Encode(response);
  if (encoded.size() <= 256 * 1024 || encoded.size() + 1 >= kFrameBytes)
    return 1;
  const auto line = encoded + '\n';
  LineBuffer buffer;
  for (size_t offset = 0; offset < line.size();) {
    const auto count = std::min<size_t>(65536, line.size() - offset);
    buffer.Push(line.data() + offset, count);
    offset += count;
    if (offset < line.size() && buffer.HasFrame()) return 2;
  }
  std::string received;
  if (!buffer.Take(received) || buffer.HasFrame() || received != encoded)
    return 3;
  const auto decoded = Decode(received);
  const auto &result = decoded.at("result").at("content");
  if (std::get<Json::Array>(result.value).at(0).at("data").string() != pixels)
    return 4;
  // The increased response allowance remains an enforced bound.
  try {
    LineBuffer oversized;
    const std::string over(kFrameBytes, 'x');
    oversized.Push(over.data(), over.size());
    return 5;
  } catch (const std::runtime_error &) {
  }
  std::cout << "MCP image frame and limit passed\n";
  return 0;
}
