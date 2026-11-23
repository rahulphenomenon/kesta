/**
 * LeafIndex: registers the Kesta LEAF scenarios (test-only).
 * One scenario per Done criterion in devpost/design-brief.md.
 */

import {scenariosIndex} from "Leaf.lspkg/Scenarios/decorator/ScenarioIndexDecorator"
import {ScenarioMetadata} from "Leaf.lspkg/Scenarios/scenario/ScenarioMetadata"

import {KestaC1OverviewStartScenario} from "./KestaC1OverviewStartScenario"
import {KestaC2HeartRateScenario} from "./KestaC2HeartRateScenario"
import {KestaC3WarningScenario} from "./KestaC3WarningScenario"
import {KestaC4PlanAndMoveScenario} from "./KestaC4PlanAndMoveScenario"
import {KestaC5PauseEndScenario} from "./KestaC5PauseEndScenario"

type TN = ScenarioMetadata["typename"]

@component
export class LeafIndex extends BaseScriptComponent {
  @scenariosIndex
  static scenariosIndex: ScenarioMetadata[] = [
    {id: "kesta-c1-overview-start", typename: KestaC1OverviewStartScenario.getTypeName() as TN},
    {id: "kesta-c2-heart-rate", typename: KestaC2HeartRateScenario.getTypeName() as TN},
    {id: "kesta-c3-five-second-warning", typename: KestaC3WarningScenario.getTypeName() as TN},
    {id: "kesta-c4-plan-and-move", typename: KestaC4PlanAndMoveScenario.getTypeName() as TN},
    {id: "kesta-c5-pause-and-end", typename: KestaC5PauseEndScenario.getTypeName() as TN},
  ]
}
