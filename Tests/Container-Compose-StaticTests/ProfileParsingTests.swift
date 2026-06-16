//===----------------------------------------------------------------------===//
// Copyright © 2025 Morris Richman and the Container-Compose project authors. All rights reserved.
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//   https://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.
//===----------------------------------------------------------------------===//

import Testing
import TestHelpers
@testable import Yams
@testable import ContainerComposeCore

@Suite("Compose Profiles - Parsing")
struct ProfileParsingTests {

    @Test("Parse profiles as a block list")
    func parseProfilesBlockList() throws {
        let yaml = """
        services:
          web:
            image: nginx:latest
            profiles:
              - frontend
              - debug
        """

        let compose = try YAMLDecoder().decode(DockerCompose.self, from: yaml)
        #expect(compose.services["web"]??.profiles == ["frontend", "debug"])
    }

    @Test("Parse profiles as an inline array")
    func parseProfilesInlineArray() throws {
        let yaml = """
        services:
          web:
            image: nginx:latest
            profiles: [frontend]
        """

        let compose = try YAMLDecoder().decode(DockerCompose.self, from: yaml)
        #expect(compose.services["web"]??.profiles == ["frontend"])
    }

    @Test("Parse profiles in scalar (single string) form")
    func parseProfilesScalar() throws {
        let yaml = """
        services:
          web:
            image: nginx:latest
            profiles: debug
        """

        let compose = try YAMLDecoder().decode(DockerCompose.self, from: yaml)
        #expect(compose.services["web"]??.profiles == ["debug"])
    }

    @Test("A service without profiles parses as nil")
    func parseNoProfiles() throws {
        let yaml = """
        services:
          web:
            image: nginx:latest
        """

        let compose = try YAMLDecoder().decode(DockerCompose.self, from: yaml)
        #expect(compose.services["web"]??.profiles == nil)
    }

    @Test("Parse the documentation profiles example")
    func parseDocsExample() throws {
        let compose = try YAMLDecoder().decode(DockerCompose.self, from: DockerComposeYamlFiles.dockerComposeYamlProfiles)
        #expect(compose.services["frontend"]??.profiles == ["frontend"])
        #expect(compose.services["phpmyadmin"]??.profiles == ["debug"])
        #expect(compose.services["backend"]??.profiles == nil)
        #expect(compose.services["db"]??.profiles == nil)
    }
}
