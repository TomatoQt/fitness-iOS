import Foundation
import zlib

/// 最小 OpenXML (.xlsx) 写入器（纯 Swift ZIP，兼容 iOS）。
enum XLSXWriter {
    static func write(sheets: [(name: String, headers: [String], rows: [[Any]])], to url: URL) throws {
        var files: [(name: String, data: Data)] = []

        var shared: [String] = []
        var sharedIndex: [String: Int] = [:]
        func sid(_ s: String) -> Int {
            if let i = sharedIndex[s] { return i }
            let i = shared.count
            shared.append(s)
            sharedIndex[s] = i
            return i
        }

        for (idx, sheet) in sheets.enumerated() {
            var xml = """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>
            """
            let allRows = [sheet.headers.map { $0 as Any }] + sheet.rows
            for (rIdx, row) in allRows.enumerated() {
                xml += "<row r=\"\(rIdx + 1)\">"
                for (cIdx, cell) in row.enumerated() {
                    let ref = cellRef(col: cIdx, row: rIdx + 1)
                    if let d = asDouble(cell) {
                        xml += "<c r=\"\(ref)\"><v>\(xmlNumber(d))</v></c>"
                    } else {
                        let i = sid(stringify(cell))
                        xml += "<c r=\"\(ref)\" t=\"s\"><v>\(i)</v></c>"
                    }
                }
                xml += "</row>"
            }
            xml += "</sheetData></worksheet>"
            files.append(("xl/worksheets/sheet\(idx + 1).xml", Data(xml.utf8)))
        }

        let sharedXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="\(shared.count)" uniqueCount="\(shared.count)">
        \(shared.map { "<si><t>\(xmlEscape($0))</t></si>" }.joined())
        </sst>
        """
        files.append(("xl/sharedStrings.xml", Data(sharedXML.utf8)))

        let workbookSheets = sheets.enumerated().map { i, s in
            "<sheet name=\"\(xmlEscape(s.name))\" sheetId=\"\(i + 1)\" r:id=\"rId\(i + 1)\"/>"
        }.joined()
        let workbook = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
        <sheets>\(workbookSheets)</sheets>
        </workbook>
        """
        files.append(("xl/workbook.xml", Data(workbook.utf8)))

        let wbRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        \(sheets.indices.map { i in
            "<Relationship Id=\"rId\(i + 1)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet\(i + 1).xml\"/>"
        }.joined())
        <Relationship Id=\"rId\(sheets.count + 1)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings\" Target=\"sharedStrings.xml\"/>
        </Relationships>
        """
        files.append(("xl/_rels/workbook.xml.rels", Data(wbRels.utf8)))

        let rootRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
        </Relationships>
        """
        files.append(("_rels/.rels", Data(rootRels.utf8)))

        let overrides = sheets.indices.map { i in
            "<Override PartName=\"/xl/worksheets/sheet\(i + 1).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>"
        }.joined()
        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
        <Default Extension="xml" ContentType="application/xml"/>
        <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
        <Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>
        \(overrides)
        </Types>
        """
        files.append(("[Content_Types].xml", Data(contentTypes.utf8)))

        let zipData = try ZipArchive.create(files: files)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try zipData.write(to: url, options: .atomic)
    }

    private static func asDouble(_ value: Any) -> Double? {
        switch value {
        case let d as Double: return d
        case let i as Int: return Double(i)
        default: return nil
        }
    }

    private static func cellRef(col: Int, row: Int) -> String {
        var n = col
        var s = ""
        repeat {
            s = String(UnicodeScalar(65 + n % 26)!) + s
            n = n / 26 - 1
        } while n >= 0
        return "\(s)\(row)"
    }

    private static func stringify(_ value: Any) -> String {
        switch value {
        case let s as String: return s
        case let i as Int: return String(i)
        case let d as Double:
            if d.rounded() == d { return String(Int(d)) }
            return String(format: "%g", d)
        default: return "\(value)"
        }
    }

    private static func xmlNumber(_ d: Double) -> String {
        if d.rounded() == d { return String(Int(d)) }
        return String(format: "%g", d)
    }

    private static func xmlEscape(_ s: String) -> String {
        s
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

/// 极简 store-only ZIP（xlsx 不要求压缩也能被 Excel/Numbers 打开）。
enum ZipArchive {
    static func create(files: [(name: String, data: Data)]) throws -> Data {
        var central = Data()
        var local = Data()
        var offset: UInt32 = 0
        for file in files {
            let nameData = Data(file.name.utf8)
            let crc = crc32(file.data)
            let size = UInt32(file.data.count)

            var localHeader = Data()
            localHeader.append(contentsOf: u32(0x04034b50))
            localHeader.append(contentsOf: u16(20)) // version needed
            localHeader.append(contentsOf: u16(0)) // flags
            localHeader.append(contentsOf: u16(0)) // method store
            localHeader.append(contentsOf: u16(0)) // time
            localHeader.append(contentsOf: u16(0)) // date
            localHeader.append(contentsOf: u32(crc))
            localHeader.append(contentsOf: u32(size))
            localHeader.append(contentsOf: u32(size))
            localHeader.append(contentsOf: u16(UInt16(nameData.count)))
            localHeader.append(contentsOf: u16(0)) // extra
            localHeader.append(nameData)
            localHeader.append(file.data)
            local.append(localHeader)

            var centralHeader = Data()
            centralHeader.append(contentsOf: u32(0x02014b50))
            centralHeader.append(contentsOf: u16(20))
            centralHeader.append(contentsOf: u16(20))
            centralHeader.append(contentsOf: u16(0))
            centralHeader.append(contentsOf: u16(0))
            centralHeader.append(contentsOf: u16(0))
            centralHeader.append(contentsOf: u16(0))
            centralHeader.append(contentsOf: u32(crc))
            centralHeader.append(contentsOf: u32(size))
            centralHeader.append(contentsOf: u32(size))
            centralHeader.append(contentsOf: u16(UInt16(nameData.count)))
            centralHeader.append(contentsOf: u16(0))
            centralHeader.append(contentsOf: u16(0))
            centralHeader.append(contentsOf: u16(0))
            centralHeader.append(contentsOf: u16(0))
            centralHeader.append(contentsOf: u32(0))
            centralHeader.append(contentsOf: u32(offset))
            centralHeader.append(nameData)
            central.append(centralHeader)

            offset += UInt32(localHeader.count)
        }

        var end = Data()
        end.append(contentsOf: u32(0x06054b50))
        end.append(contentsOf: u16(0))
        end.append(contentsOf: u16(0))
        end.append(contentsOf: u16(UInt16(files.count)))
        end.append(contentsOf: u16(UInt16(files.count)))
        end.append(contentsOf: u32(UInt32(central.count)))
        end.append(contentsOf: u32(offset))
        end.append(contentsOf: u16(0))

        var out = Data()
        out.append(local)
        out.append(central)
        out.append(end)
        return out
    }

    private static func u16(_ v: UInt16) -> [UInt8] {
        [UInt8(v & 0xff), UInt8((v >> 8) & 0xff)]
    }

    private static func u32(_ v: UInt32) -> [UInt8] {
        [
            UInt8(v & 0xff),
            UInt8((v >> 8) & 0xff),
            UInt8((v >> 16) & 0xff),
            UInt8((v >> 24) & 0xff),
        ]
    }

    private static func crc32(_ data: Data) -> UInt32 {
        data.withUnsafeBytes { buffer in
            let ptr = buffer.bindMemory(to: UInt8.self).baseAddress
            return UInt32(zlib.crc32(0, ptr, UInt32(data.count)))
        }
    }
}
