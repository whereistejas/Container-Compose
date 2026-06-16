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
@testable import ContainerComposeCore

/// Tests ported from the Compose reference implementation, compose-go v2.11.0
/// (`types/project_test.go`), which exercises the profile-filtering and
/// service-selection algorithm that `Service.selectServices` reimplements.
///
/// The fixture mirrors compose-go's `makeProject()`:
///
///   service_1: (no profile)
///   service_2: profiles [foo], depends_on service_1
///   service_3: profiles [bar], depends_on service_2
///   service_4: profiles [zot], depends_on service_2   // see TODO(required)
///   service_5: profiles [zot]
///   service_6: (no profile)                           // see TODO(links)
///
/// Two attributes of the original fixture are not modeled by this tool yet, so
/// the corresponding compose-go assertions cannot be ported verbatim:
///
/// - TODO(required): compose-go declares service_4's dependency on service_2 as
///   `required: false`. With a non-required dependency, a *disabled* service_2
///   only produces a warning and the edge is dropped. Our `Service.depends_on`
///   is a plain `[String]` (every dependency is implicitly required), so the
///   same situation raises `ComposeError.disabledDependency` instead. Supporting
///   the long-form `depends_on` (`condition` / `restart` / `required`) would let
///   us reproduce compose-go's warn-and-drop behavior. Until then we do not
///   assert any case that targets service_4.
///
/// - TODO(links): compose-go's service_6 uses `links: [service_1]`. Per the
///   compose-spec, `links` / `extends` / `service:xxx` references do not
///   auto-enable a profile-disabled target; the loader normalizes them into an
///   implicit *required* `depends_on`, which then errors if the target is
///   disabled. We do not model `links`, so service_6 has no dependency edge
///   here. (This happens to match compose-go's `Test_ForServices`, which also
///   does not pull in the link target — but only because links are inert here.)
///
/// Intentionally not ported: `Test_ServiceProfiles` (uses the `GetProfiles`
/// collection API we don't expose), `Test_ForServicesIgnoreDependencies` (needs
/// a `--no-deps` option we don't have), and the `WithServicesEnabled`-only step
/// of `Test_ApplyProfiles` (an internal enable step with no following selection,
/// which our fused `selectServices` does not expose on its own).
@Suite("Compose Profiles - ported from compose-go")
struct ProfileComposeGoPortTests {

    private func makeProject() -> [(serviceName: String, service: Service)] {
        [
            ("service_1", Service(image: "service_1")),
            ("service_2", Service(image: "service_2", depends_on: ["service_1"], profiles: ["foo"])),
            ("service_3", Service(image: "service_3", depends_on: ["service_2"], profiles: ["bar"])),
            // TODO(required): in compose-go this depends_on is `required: false`.
            ("service_4", Service(image: "service_4", depends_on: ["service_2"], profiles: ["zot"])),
            ("service_5", Service(image: "service_5", profiles: ["zot"])),
            // TODO(links): in compose-go service_6 has `links: [service_1]`.
            ("service_6", Service(image: "service_6")),
        ]
    }

    private func selectNames(requested: [String], active: Set<String>) throws -> Set<String> {
        let selected = try Service.selectServices(makeProject(), requestedServices: requested, activeProfiles: active)
        return Set(selected.map(\.serviceName))
    }

    /// compose-go `Test_NoProfiles`: `WithProfiles(nil)` keeps only the
    /// profile-less services.
    @Test("Test_NoProfiles: no active profiles -> service_1, service_6")
    func noProfiles() throws {
        #expect(try selectNames(requested: [], active: []) == ["service_1", "service_6"])
    }

    /// compose-go `Test_ApplyProfiles` (the `WithProfiles(["foo"])` step):
    /// enables service_2 (profile foo) plus the always-on services.
    @Test("Test_ApplyProfiles: profile foo -> service_1, service_2, service_6")
    func applyProfileFoo() throws {
        #expect(try selectNames(requested: [], active: ["foo"]) == ["service_1", "service_2", "service_6"])
    }

    /// compose-go `Test_ForServices`: selecting service_2 also pulls in its
    /// required dependency service_1 (and nothing else).
    @Test("Test_ForServices: select service_2 -> service_1, service_2")
    func forServicesPullsDependency() throws {
        #expect(try selectNames(requested: ["service_2"], active: []) == ["service_1", "service_2"])
    }

    /// compose-go `Test_ForServices`: selecting service_6 yields only service_6
    /// — its link to service_1 is not a dependency. (Matches for us because
    /// `links` is not modeled; see TODO(links).)
    @Test("Test_ForServices: select service_6 -> only service_6")
    func forServicesDoesNotPullLink() throws {
        #expect(try selectNames(requested: ["service_6"], active: []) == ["service_6"])
    }
}
