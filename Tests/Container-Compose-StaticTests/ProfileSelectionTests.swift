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

@Suite("Compose Profiles - activeProfiles precedence")
struct ActiveProfilesTests {

    @Test("CLI --profile flags become active profiles")
    func fromCLI() {
        #expect(activeProfiles(cliProfiles: ["frontend", "debug"], environment: [:]) == ["frontend", "debug"])
    }

    @Test("COMPOSE_PROFILES is parsed as a comma-separated list when no flags are set")
    func fromEnv() {
        #expect(activeProfiles(cliProfiles: [], environment: ["COMPOSE_PROFILES": "frontend, debug"]) == ["frontend", "debug"])
    }

    @Test("CLI flags take precedence: COMPOSE_PROFILES is ignored when --profile is set")
    func cliOverridesEnv() {
        // Per the Docker Compose CLI: if the flag is set, the env var is ignored
        // (not merged).
        let active = activeProfiles(cliProfiles: ["frontend"], environment: ["COMPOSE_PROFILES": "debug"])
        #expect(active == ["frontend"])
    }

    @Test("No flags and no env var yields no active profiles")
    func empty() {
        #expect(activeProfiles(cliProfiles: [], environment: [:]).isEmpty)
    }

    @Test("Empty COMPOSE_PROFILES yields no active profiles")
    func emptyEnv() {
        #expect(activeProfiles(cliProfiles: [], environment: ["COMPOSE_PROFILES": ""]).isEmpty)
    }
}

@Suite("Compose Profiles - isEnabled")
struct ServiceIsEnabledTests {

    @Test("A service without profiles is always enabled")
    func noProfiles() {
        let service = Service(image: "nginx")
        #expect(service.isAlwaysEnabled)
        #expect(service.isEnabled(forActiveProfiles: []))
        #expect(service.isEnabled(forActiveProfiles: ["debug"]))
    }

    @Test("A profiled service is disabled when none of its profiles are active")
    func disabledWhenInactive() {
        let service = Service(image: "phpmyadmin", profiles: ["debug"])
        #expect(!service.isAlwaysEnabled)
        #expect(!service.isEnabled(forActiveProfiles: []))
        #expect(!service.isEnabled(forActiveProfiles: ["frontend"]))
    }

    @Test("A profiled service is enabled when any of its profiles is active")
    func enabledWhenActive() {
        let service = Service(image: "phpmyadmin", profiles: ["debug", "extra"])
        #expect(service.isEnabled(forActiveProfiles: ["debug"]))
        #expect(service.isEnabled(forActiveProfiles: ["extra"]))
    }

    @Test("The wildcard profile enables every profiled service")
    func wildcard() {
        let service = Service(image: "phpmyadmin", profiles: ["debug"])
        #expect(service.isEnabled(forActiveProfiles: ["*"]))
    }
}

@Suite("Compose Profiles - selectServices")
struct SelectServicesTests {

    private func docsServices() throws -> [(serviceName: String, service: Service)] {
        let compose = try YAMLDecoder().decode(DockerCompose.self, from: DockerComposeYamlFiles.dockerComposeYamlProfiles)
        return compose.services.compactMap { name, service in
            guard let service else { return nil }
            return (name, service)
        }
    }

    @Test("No targets, no active profiles -> only profile-less services")
    func defaultSelection() throws {
        let selected = try Service.selectServices(docsServices(), requestedServices: [], activeProfiles: [])
        #expect(Set(selected.map(\.serviceName)) == ["backend", "db"])
    }

    @Test("No targets, debug active -> profile-less + debug services")
    func debugProfile() throws {
        let selected = try Service.selectServices(docsServices(), requestedServices: [], activeProfiles: ["debug"])
        #expect(Set(selected.map(\.serviceName)) == ["backend", "db", "phpmyadmin"])
    }

    @Test("No targets, multiple profiles active")
    func multipleProfiles() throws {
        let selected = try Service.selectServices(docsServices(), requestedServices: [], activeProfiles: ["frontend", "debug"])
        #expect(Set(selected.map(\.serviceName)) == ["backend", "db", "frontend", "phpmyadmin"])
    }

    @Test("No targets, wildcard -> all services")
    func wildcard() throws {
        let selected = try Service.selectServices(docsServices(), requestedServices: [], activeProfiles: ["*"])
        #expect(Set(selected.map(\.serviceName)) == ["backend", "db", "frontend", "phpmyadmin"])
    }

    @Test("Explicitly targeting a profiled service bypasses its profile and pulls in its dependencies")
    func explicitTargetBypassesProfile() throws {
        // phpmyadmin is gated behind `debug` and depends on db; targeting it
        // directly starts it and db without enabling `debug` for siblings.
        let selected = try Service.selectServices(docsServices(), requestedServices: ["phpmyadmin"], activeProfiles: [])
        #expect(Set(selected.map(\.serviceName)) == ["phpmyadmin", "db"])
    }

    @Test("Explicit target does not enable sibling services sharing the same profile")
    func explicitTargetDoesNotEnableSiblings() throws {
        let extra = Service(image: "extra", profiles: ["debug"])
        let phpmyadmin = Service(image: "phpmyadmin", depends_on: ["db"], profiles: ["debug"])
        let db = Service(image: "mysql")
        let services: [(String, Service)] = [("extra", extra), ("phpmyadmin", phpmyadmin), ("db", db)]

        let selected = try Service.selectServices(services, requestedServices: ["phpmyadmin"], activeProfiles: [])
        let names = Set(selected.map(\.serviceName))
        #expect(names == ["phpmyadmin", "db"])
        #expect(!names.contains("extra"))
    }

    @Test("Transitive dependencies of an explicit target are pulled in")
    func transitiveDependencies() throws {
        let web = Service(image: "nginx", depends_on: ["app"])
        let app = Service(image: "app", depends_on: ["db"])
        let db = Service(image: "postgres")
        let unrelated = Service(image: "redis")
        let services: [(String, Service)] = [("web", web), ("app", app), ("db", db), ("unrelated", unrelated)]

        let selected = try Service.selectServices(services, requestedServices: ["web"], activeProfiles: [])
        #expect(Set(selected.map(\.serviceName)) == ["web", "app", "db"])
    }

    @Test("Explicit target scopes to that service + deps; an unrelated active profile does not add siblings")
    func explicitTargetScopesToTargetAndDeps() throws {
        // Per compose-spec: `up backend --profile frontend` starts only backend
        // (+ its dependencies). The frontend-profile service is NOT started just
        // because the profile is active — explicit targets scope the operation.
        let selected = try Service.selectServices(docsServices(), requestedServices: ["backend"], activeProfiles: ["frontend"])
        let names = Set(selected.map(\.serviceName))
        #expect(names == ["backend"])
        #expect(!names.contains("frontend"))
        #expect(!names.contains("phpmyadmin"))
    }
}

/// Reproduces the eight edge cases from the compose-spec "Profiles" illustrative
/// example (foo / bar[test] / baz[test]→bar / zot[debug]→bar).
@Suite("Compose Profiles - spec illustrative example")
struct ProfileSpecExampleTests {

    private func services() throws -> [(serviceName: String, service: Service)] {
        let compose = try YAMLDecoder().decode(DockerCompose.self, from: DockerComposeYamlFiles.dockerComposeYamlProfilesSpec)
        return compose.services.compactMap { name, service in
            guard let service else { return nil }
            return (name, service)
        }
    }

    private func names(_ requested: [String], _ active: Set<String>) throws -> Set<String> {
        Set(try Service.selectServices(services(), requestedServices: requested, activeProfiles: active).map(\.serviceName))
    }

    @Test("No profile enabled -> only foo")
    func noProfile() throws {
        #expect(try names([], []) == ["foo"])
    }

    @Test("Profile test -> foo, bar, baz")
    func testProfile() throws {
        #expect(try names([], ["test"]) == ["foo", "bar", "baz"])
    }

    @Test("Profile debug alone is invalid: zot depends on bar (test, inactive)")
    func debugProfileInvalid() throws {
        #expect(throws: ComposeError.self) {
            _ = try names([], ["debug"])
        }
    }

    @Test("Profiles debug + test -> all services")
    func debugAndTest() throws {
        #expect(try names([], ["debug", "test"]) == ["foo", "bar", "baz", "zot"])
    }

    @Test("Explicit bar (no profile enabled) -> only bar")
    func explicitBar() throws {
        #expect(try names(["bar"], []) == ["bar"])
    }

    @Test("Explicit baz -> baz, and bar pulled in via depends_on")
    func explicitBaz() throws {
        #expect(try names(["baz"], []) == ["baz", "bar"])
    }

    @Test("Explicit zot (no profile) is invalid: zot and bar share no profile")
    func explicitZotInvalid() throws {
        #expect(throws: ComposeError.self) {
            _ = try names(["zot"], [])
        }
    }

    @Test("Explicit zot with test enabled -> debug auto-enabled, bar pulled in")
    func explicitZotWithTest() throws {
        #expect(try names(["zot"], ["test"]) == ["zot", "bar"])
    }
}
