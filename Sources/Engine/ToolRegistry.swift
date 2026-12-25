import Foundation

/// Holds the registered tools and produces the model-facing definitions from each tool's own schema.
actor ToolRegistry {
    private var tools: [String: any Tool] = [:]

    init(tools: [any Tool] = []) {
        for tool in tools {
            self.tools[type(of: tool).name] = tool
        }
    }

    var definitions: [ToolDefinition] {
        tools.values.map { tool in
            let type = type(of: tool)
            return ToolDefinition(
                name: type.name,
                description: type.description,
                schema: type.schema,
                tier: type.tier
            )
        }
        .sorted { $0.name < $1.name }
    }

    func tool(named name: String) -> (any Tool)? {
        tools[name]
    }
}
