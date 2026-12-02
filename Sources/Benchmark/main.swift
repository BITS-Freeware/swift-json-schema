import Foundation
import JSONSchema

// A small, self-contained benchmark. It builds a few representative
// (schema, instance) workloads, validates each many times and reports
// throughput. It is deterministic (no randomness) and fast enough to run
// locally; it is not part of the test suite.

struct Workload {
    let name: String
    let schema: JSONValue
    let instances: [JSONValue]
}

func parse(_ s: String) -> JSONValue {
    guard let v = try? JSONValue.parse(s) else {
        fatalError("bad JSON: \(s)")
    }
    return v
}

func makeWorkloads() -> [Workload] {
    // 1. Flat object with a handful of typed properties.
    let flatSchema = parse(#"""
    {
      "type": "object",
      "required": ["id", "name"],
      "properties": {
        "id": { "type": "integer" },
        "name": { "type": "string", "minLength": 1 },
        "active": { "type": "boolean" },
        "score": { "type": "number", "minimum": 0, "maximum": 100 }
      }
    }
    """#)
    var flatInstances: [JSONValue] = []
    for i in 0..<200 {
        let inst = parse(#"{"id": \#(i), "name": "user-\#(i)", "active": \#(i % 2 == 0), "score": \#(Double(i % 101))}"#)
        flatInstances.append(inst)
    }

    // 2. Nested object with arrays and a $ref.
    let nestedSchema = parse(#"""
    {
      "$schema": "https://json-schema.org/draft/2020-12/schema",
      "$id": "http://localhost:1234/nested",
      "type": "object",
      "required": ["items"],
      "properties": {
        "items": { "type": "array", "items": { "$ref": "#/definitions/item" } }
      },
      "definitions": {
        "item": {
          "type": "object",
          "required": ["kind"],
          "properties": {
            "kind": { "type": "string", "enum": ["a", "b", "c"] },
            "value": { "type": "number" }
          }
        }
      }
    }
    """#)
    var nestedInstances: [JSONValue] = []
    for i in 0..<200 {
        let n = 1 + (i % 5)
        var parts: [String] = []
        for j in 0..<n {
            parts.append(#"{"kind": "a", "value": \#(Double(j))}"#)
        }
        let items = "[" + parts.joined(separator: ",") + "]"
        nestedInstances.append(parse(#"{"items": \#(items)}"#))
    }

    // 3. Format assertions (email + ipv4) with the option on.
    let formatSchema = parse(#"""
    {
      "type": "object",
      "properties": {
        "email": { "type": "string", "format": "email" },
        "ip": { "type": "string", "format": "ipv4" }
      }
    }
    """#)
    var formatInstances: [JSONValue] = []
    for i in 0..<200 {
        let email = "alice\(i)@example.com"
        let ip = "10.0.\(i % 255).1"
        let json = "{\"email\": \"\(email)\", \"ip\": \"\(ip)\"}"
        formatInstances.append(parse(json))
    }

    return [
        Workload(name: "flat-object", schema: flatSchema, instances: flatInstances),
        Workload(name: "nested-ref", schema: nestedSchema, instances: nestedInstances),
        Workload(name: "formats", schema: formatSchema, instances: formatInstances),
    ]
}

func run() {
    let iterations = 50
    let workloads = makeWorkloads()

    print("JSONSchema benchmark")
    print("iterations per workload: \(iterations)")
    print("")

    for w in workloads {
        let resolver = SchemaResolver(root: w.schema, external: [:], dialect: .v2020_12)
        let validator = Validator(resolver: resolver, dialect: .v2020_12, validateFormats: w.name == "formats")

        // Warm up.
        for inst in w.instances.prefix(20) {
            _ = validator.validate(inst, schema: w.schema, base: "http://localhost:1234/")
        }

        let start = Date()
        var totalValid = 0
        for _ in 0..<iterations {
            for inst in w.instances {
                if validator.validate(inst, schema: w.schema, base: "http://localhost:1234/") {
                    totalValid += 1
                }
            }
        }
        let elapsed = Date().timeIntervalSince(start)
        let total = w.instances.count * iterations
        let perOp = elapsed / Double(total) * 1_000_000_000
        print("\(w.name): \(total) validations in \(String(format: "%.3f", elapsed))s -> \(String(format: "%.1f", perOp)) ns/op, \(totalValid) valid")
    }
}

run()
