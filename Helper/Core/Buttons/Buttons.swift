//
// --------------------------------------------------------------------------
// Buttons.swift
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2022
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

import Cocoa

@objc class Buttons: NSObject {
    
    /// Ivars

    static private var clickCycle = ClickCycle()
    static private var buttonModifiers = ButtonModifiers()
    static private var radialMenu: RadialMenuController?
    @objc static var useButtonModifiers = false
    
    /// Vars that we only update once per clickCycle
    static var modifiers = NSDictionary()
    static var modifications = NSDictionary()
    static var maxClickLevel: Int = -1
    
    /// Init
    private static var isInitialized = false
    private static func coolInitialize() {
        isInitialized = true
    }
    
    /// Handling input
    
    @objc static func handleInput(device: Device, button: NSNumber, downNotUp mouseDown: Bool, event: CGEvent?) -> MFEventPassThroughEvaluation {
        assertRunLoop(IOThread.runLoop())

        let passThroughEvaluation = kMFEventPassThroughRefusal
        
            /// Init
        if !isInitialized { coolInitialize() }

        if let menu = radialMenu, let evaluation = handleRadialInput(menu, device: device, button: button, down: mouseDown) {
            return evaluation
        }
        
        /// Get remaps
        /// Accessing the dict like this is super slow. Casting to NSDictionary and using NSDictionary API to access it's values might fix that. See https://stackoverflow.com/questions/57555444/accessing-object-c-nsdictionary-values-in-swift-is-slow
        let remaps = Remap.remaps
        
        /// Update stuff when clickCycle starts
        
        let clickCycleIsActive = clickCycle.isActiveFor(device: device, button: button)
        if mouseDown && !clickCycleIsActive {
            
            /// Update active device
            if let event {
                HelperState.shared.updateActiveDevice(event: event)
            } else {
                HelperState.shared.updateActiveDevice(device: device)
            }
            
            /// Update modifications
            let remaps = Remap.remaps /// Why aren't we reusing the remaps from above?
            self.modifiers = Modifiers.modifiers(with: event)
            self.modifications = Remap.modifications(withModifiers: modifiers) ?? NSDictionary()
            
            /// Get max clickLevel
            self.maxClickLevel = 0
            if mouseDown {
                self.maxClickLevel = RemapsAnalyzer.maxLevel(forButton: button, remaps: remaps, modificationsActingOnThisButton: modifications)
            }
            
        }
        
        /// Decide passthrough
        if self.maxClickLevel == 0 {
            return kMFEventPassThroughApproval
        }
        
        /// Call through clickCycle
        clickCycle.handleClick(device: device, button: ButtonNumber(truncating: button), downNotUp: mouseDown, maxClickLevel: maxClickLevel,
                               triggerCallback: { triggerPhase, clickLevel, device, buttonNumber, onRelease in
            ///
            /// Update modifiers
            ///
            
            if useButtonModifiers {
                
                if triggerPhase == .press {
                    self.buttonModifiers.update(withButton: MFMouseButtonNumber(button.uint32Value), clickLevel: clickLevel, downNotUp: true)
                    onRelease.append {
                        self.buttonModifiers.update(withButton: MFMouseButtonNumber(button.uint32Value), clickLevel: clickLevel, downNotUp: false)
                    }
                }
            }
            
            ///
            /// Send triggers
            ///
            
            /// Debug
            DDLogDebug("triggerCallback - lvl: \(clickLevel), phase: \(triggerPhase), btn: \(buttonNumber), dev: \"\(device.name())\"")
            
            /// Asses 'mappingLandscape'
            ///     In theory we only have to do this on mouse down, because on mouse up the clickLevel doesn't change, and so no params for `assessMappingLandscape()` change
            
            var clickActionOfThisLevelExists: ObjCBool = false
            var effectForMouseDownStateOfThisLevelExists: ObjCBool = false
            var effectOfGreaterLevelExists: ObjCBool = false
            
            RemapsAnalyzer.assessMappingLandscape(withButton: button as NSNumber, level: clickLevel as NSNumber, modificationsActingOnThisButton: modifications, remaps: remaps, thisClickDoBe: &clickActionOfThisLevelExists, thisDownDoBe: &effectForMouseDownStateOfThisLevelExists, greaterDoBe: &effectOfGreaterLevelExists)

            let levels = modifications.object(forKey: button) as? NSDictionary
            let mapping = levels?.object(forKey: clickLevel) as? NSDictionary
            let binding = RadialBinding(mapping: mapping, button: button, level: clickLevel)
            if triggerPhase == .press, let binding {
                let menu = RadialMenuController(binding: binding, device: device, event: event)
                radialMenu = menu
                // If the button also has a drag, give it the usual head start.
                // Otherwise a flick can be recognized from the very first delta.
                if !ModifiedDrag.isTracking() {
                    menu.trackMovement()
                    clickCycle.setHoldDelay(RadialGesture.revealDelay)
                }
            }
            
            /// Create trigger -> action map based on mappingLandscape
            
            var map: [ClickCycleTriggerPhase: (String, MFActionPhase)] = Dictionary(minimumCapacity: 3)
            
            /// Map for click actions
            if clickActionOfThisLevelExists.boolValue || binding?.fallbackClick != nil {
                if effectOfGreaterLevelExists.boolValue {
                    map[.levelExpired]          = ("click", kMFActionPhaseCombined)
                } else if effectForMouseDownStateOfThisLevelExists.boolValue {
                    map[.release]               = ("click", kMFActionPhaseCombined)
                    //map[.releaseFromHold]       = ("click", kMFActionPhaseCombined)
                } else {
                    map[.press]                 = ("click", kMFActionPhaseStart)
                }
            }
            
            /// Map for hold actions
            if effectForMouseDownStateOfThisLevelExists.boolValue {
                map[.hold]                  = ("hold", kMFActionPhaseStart)
            }
            
            /// Get action for current trigger
            ///     This code is horrible to write in Swift. Deal with remapsDict in Objc whenever possible

            /// Get actionArray
            guard
                let (duration, startOrEnd) = map[triggerPhase],
                let actionArray = mapping?.object(forKey: duration) as? NSArray
                    ?? (duration == kMFButtonTriggerDurationClick ? binding?.fallbackClick : nil)
            else {
                return /// Return if there's no action array to send
            }
            
            /// Add modifiers to actionArray for addMode. See Remap -> addMode for context
            ///     Edit: We don't need this anymore now that we're using the addModeSwizzler
            //if actionArray[0][kMFActionDictKeyType] as! String == kMFActionDictTypeAddModeFeedback {
            //    actionArray[0][kMFRemapsKeyModificationPrecondition] = self.modifiers
            //}

            /// Notify TrialCounter.swift
            TrialCounter.shared.handleUse()
            
            /// Execute actionArray
            if triggerPhase == .hold, binding != nil {
                radialMenu?.reveal()
            } else if startOrEnd == kMFActionPhaseCombined {
                Actions.executeActionArray(actionArray, phase: kMFActionPhaseCombined)
            } else if startOrEnd == kMFActionPhaseStart {
                Actions.executeActionArray(actionArray, phase: kMFActionPhaseStart)
                onRelease.append {
                    DDLogDebug("triggerCallback - unconditionalRelease button \(button)")
                    Actions.executeActionArray(actionArray, phase: kMFActionPhaseEnd)
                }
            }
            
            /// Notify triggering button
            ///     For levelExpired and .releaseFromHold, we know that the clickCycle will be killed right after this callback.
            ///     In that case it might not be necessary to notify the triggering button.
            ///     Edit: We also want to kill the triggering button as a modifier though
            self.handleButtonHasHadDirectEffect(device: device, button: button)
            
            /// Notify modifiers
            ///     (Probably unnecessary, because the only modifiers that can be "deactivated" are buttons. And since there's only one clickCycle, any buttons modifying the current one should already be zombified)
            ///
            Modifiers.handleModificationHasBeenUsed()
        })
        
        return passThroughEvaluation
    }

    @objc static func cancelInput(device: Device, button: NSNumber) {
        assertRunLoop(IOThread.runLoop())
        if let menu = radialMenu, menu.press.device === device, menu.press.binding.button == button {
            menu.cancel()
            radialMenu = nil
        }
        clickCycle.cancelPress(device: device, button: button)
    }

    @objc static func cancelRadialMenu() {
        guard let menu = radialMenu else { return }
        menu.cancel()
        radialMenu = nil
        clickCycle.cancelPress(device: menu.press.device, button: menu.press.binding.button)
    }

    @objc static func radialDeviceDidDetach(_ device: Device) {
        if radialMenu?.press.device === device { cancelRadialMenu() }
    }

    @objc static func radialButtonsChanged(_ buttons: MFEventType) {
        guard let menu = radialMenu,
              buttons & MFEventType_From_MFMouseButtonNumber(MFMouseButtonNumber(menu.press.binding.button.uint32Value)) == 0
        else { return }
        // Releasing the button modifier can call back into SwitchMaster. Wait
        // until it has finished changing the set of captured buttons.
        mfrun(IOThread.runLoop()) {
            if radialMenu === menu { cancelRadialMenu() }
        }
    }

    @objc static func moveRadialMenu(_ event: CGEvent) -> Bool {
        radialMenu?.move(event) ?? false
    }

    /// Return nil to continue through ClickCycle, including unconditional release callbacks.
    private static func handleRadialInput(_ menu: RadialMenuController, device: Device, button: NSNumber,
                                          down: Bool) -> MFEventPassThroughEvaluation? {
        if down {
            // A chord supersedes the gesture. Keep button modifiers alive until
            // their corresponding physical releases.
            menu.cancel()
            radialMenu = nil
            clickCycle.kill()
            return nil
        }
        guard button == menu.press.binding.button else { return nil }
        guard let result = menu.release(device: device, button: button) else {
            // Ignore unrelated mice. If the sender disappeared mid-press, we
            // can't safely commit an action or keep intercepting pointer motion.
            if device === Device.strange() || menu.press.device === Device.strange() {
                cancelRadialMenu()
                return kMFEventPassThroughRefusal
            }
            return kMFEventPassThroughApproval
        }
        radialMenu = nil
        if result == .tap { return nil }
        // A flick can finish before the hold timer. Consume its click just as
        // the ordinary hold path would have done.
        if !menu.press.gesture.isVisible {
            TrialCounter.shared.handleUse()
            handleButtonHasHadDirectEffect(device: device, button: button)
            Modifiers.handleModificationHasBeenUsed()
        }
        if case .perform(let index) = result, let action = menu.menu.items[index].action {
            Actions.executeActionArray([action], phase: kMFActionPhaseCombined)
        }
        return nil
    }
    
    
    /// Effect feedback
    
    private static func handleButtonHasHadDirectEffect(device: Device, button: NSNumber) {
        /// Validate
        /// Might wanna `assert(clickCycleIsActive)`
        assert(isInitialized)

        /// Do stuff
        if self.clickCycle.isActiveFor(device: device, button: button) {
            self.clickCycle.kill()
        }
        if useButtonModifiers {
            self.buttonModifiers.killButton(MFMouseButtonNumber(rawValue: button.uint32Value)) /// Not sure abt this
        }
    }
    
    @objc static func handleButtonHasHadEffectAsModifier(button: NSNumber) {

        assertRunLoop(IOThread.runLoop())

        /// Validate
        /// Might wanna `assert(buttonIsHeld)`
        assert(isInitialized)
        /// Do stuff
        if self.clickCycle.isActiveFor(button: button) {
            if radialMenu?.press.binding.button == button {
                radialMenu?.cancel()
                radialMenu = nil
            }
            self.clickCycle.kill()
        }
    }
}
