//
//  TopNotchSwitch.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2021/11/30.
//

import Cocoa
import UniformTypeIdentifiers
import AVFoundation
import Switches
import Defines
import OSLog
import Extensions

final class TopNotchSwitch: SwitchProvider, @unchecked Sendable, CurrentScreen {
    weak var delegate: SwitchDelegate?
    var type: SwitchType = .topNotch
    // MARK: - private properties
    
    private var notchHeight:CGFloat = 0
    
    // MARK:- SwitchProvider functions

    @MainActor
    func currentStatus() async -> Bool {
        guard let store = wallpaperStore,
              let screen = getScreenWithMouse(),
              let path = NSWorkspace.shared.desktopImageURL(for: screen) else { return false }
        return store.isProcessedWallpaper(path)
    }
    
    @MainActor
    func operateSwitch(isOn: Bool) async throws {
        var success = false
        if isOn {
            success = await hiddenNotch()
        } else {
            success = await recoverNotch()
        }
        if !success {
            throw SwitchError.OperationFailed
        }
    }
    
    func isVisible() -> Bool {
        return self.isNotchScreen
    }

    @MainActor
    func currentInfo() async -> String {
        return ""
    }
    
    // MARK: - private functions
    
    private var isNotchScreen: Bool {
        guard let screen = getScreenWithMouse() else { return false }
        guard let topLeftArea = screen.auxiliaryTopLeftArea, let _ = screen.auxiliaryTopRightArea else {
            #if DEBUG
            // Debug builds expose Hide Notch on notch-less screens so it can be tested anywhere.
            let menuBarHeight = NSApplication.shared.mainMenu?.menuBarHeight ?? 0
            notchHeight = menuBarHeight > 0 ? menuBarHeight : NSStatusBar.system.thickness
            Logger.internalSwitch.debug("no notch; debug notchHeight:\(self.notchHeight)")
            return true
            #else
            return false
            #endif
        }

        // auxiliaryTopLeftArea is not equivalent to the menu bar's height, so prefer the real menu bar height.
        let menuBarHeight = NSApplication.shared.mainMenu?.menuBarHeight ?? 0
        notchHeight = menuBarHeight > 0 ? menuBarHeight : topLeftArea.height + 5
        Logger.internalSwitch.debug("get notchHeight:\(self.notchHeight)")
        return true
    }
    
    private var wallpaperStore: TopNotchWallpaperStore? {
        myAppPath.map { TopNotchWallpaperStore(appDirectory: URL(fileURLWithPath: $0)) }
    }

    private var myAppPath: String? {
        let appBundleID = Bundle.main.infoDictionary?["CFBundleName"] as! String
        let paths = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).map(\.path)
        let directory = paths.first
        let myAppPath = directory?.appendingPathComponent(string: appBundleID)
        return myAppPath
    }

    /// Restores the wallpaper from the current screen's processed one. Falls back
    /// through the recorded source, the cached original, and the system default so
    /// a deleted cache (e.g. after reinstalling) can't leave the black bar stuck.
    @MainActor
    private func recoverNotch() async -> Bool {
        guard let store = wallpaperStore,
              let screen = getScreenWithMouse(),
              let current = NSWorkspace.shared.desktopImageURL(for: screen) else { return false }
        guard store.isProcessedWallpaper(current) else { return true }

        for candidate in store.restoreCandidates(for: current) {
            if setDesktopImageURL(url: candidate) {
                Logger.internalSwitch.info("restored wallpaper from \(candidate.path)")
                return true
            }
            Logger.internalSwitch.warning("failed to restore wallpaper from \(candidate.path)")
        }
        Logger.internalSwitch.error("no wallpaper could be restored for \(current.path)")
        return false
    }
  
    @MainActor private func hiddenNotch() async -> Bool {
        let workspace = NSWorkspace.shared
        guard let screen = getScreenWithMouse() else {return false}
        guard let path = workspace.desktopImageURL(for: screen) else {return false}
        guard let store = wallpaperStore else { return false }
        if store.isProcessedWallpaper(path) { return true }
        // Switch instances are created per call, so measure the bar height for
        // this instance; otherwise it stays 0 and no black bar is drawn.
        guard isNotchScreen, notchHeight > 0 else {
            Logger.internalSwitch.error("cannot hide notch: no notch height for current screen")
            return false
        }
        if store.isCachedOriginal(path) {
            let processedURL = store.processedURL(named: path.lastPathComponent)
            if store.fileExists(processedURL) {
                return setDesktopImageURL(url: processedURL)
            }
        }
        Logger.internalSwitch.debug("original path:\(path)")
        guard let currentWallpaperImage = NSImage(contentsOf: path) else {
            return false
        }
        if path.pathExtension == "heic" {
            var metaDataTag:HeicMetaDataTag?
            do {
                let imagaDate = try Data(contentsOf: path)
                metaDataTag = try extractMetaData(imageData: imagaDate)
            } catch {
                return false
            }

            guard let metaDataTag = metaDataTag else {
                return false
            }

            let success = hideHeicDesktopNotch(image: currentWallpaperImage, metaDataTag: metaDataTag, sourceURL: path)
            return success
        } else {
            let success = hideSingleDesktopNotch(image: currentWallpaperImage, sourceURL: path)
            return success
        }
    }
    
    private func extractMetaData(imageData:Data) throws -> HeicMetaDataTag{
        let imageSource = CGImageSourceCreateWithData(imageData as CFData, nil)
        guard let imageSourceValue = imageSource else {
            throw MetadataExtractorError.imageSourceNotCreated
        }
        
        let imageMetadata = CGImageSourceCopyMetadataAtIndex(imageSourceValue, 0, nil)
        guard let imageMetadataValue = imageMetadata else {
            throw MetadataExtractorError.imageMetadataNotCreated
        }
        var tagType:String = ""
        var plist:String = ""
        CGImageMetadataEnumerateTagsUsingBlock(imageMetadataValue, nil, nil) { (value, metadataTag) -> Bool in

            let valueString = value as String
            Logger.internalSwitch.debug("---------------------------------------------------")
            Logger.internalSwitch.debug("Metadata key: \(valueString)")

            let tag = CGImageMetadataTagCopyValue(metadataTag)
            
            guard let valueTag = tag as? String else {
                Logger.internalSwitch.error("Error during convert tag into string")
                return true
            }
            Logger.internalSwitch.debug("\(valueTag)")
            if valueString.starts(with: "apple_desktop:solar") {
                tagType = "solar"
                plist = valueTag
            } else if valueString.starts(with: "apple_desktop:h24") {
                tagType = "h24"
                plist = valueTag
            } else if valueString.starts(with: "apple_desktop:apr") {
                tagType = "apr"
                plist = valueTag
            }
            return true
        }
        return HeicMetaDataTag(type: tagType, plist: plist)
    }
    
    private func hideHeicDesktopNotch(image:NSImage, metaDataTag:HeicMetaDataTag, sourceURL: URL) -> Bool {
        let imageReps = image.representations
        if imageReps.count == 1 && metaDataTag.type == "" {
            return hideSingleDesktopNotch(image: image, sourceURL: sourceURL)
        }
        
        var imageData: Data? = nil
        let destinationData = NSMutableData()
        let options = [kCGImageDestinationLossyCompressionQuality: 0.9]
        
        guard let imageDestination = CGImageDestinationCreateWithData(destinationData, AVFileType.heic as CFString, imageReps.count, nil) else {return false}
        
        for index in 0..<imageReps.count {
            if let imageRep = imageReps[index] as? NSBitmapImageRep {
                let nsImage = NSImage()
                nsImage.addRepresentation(imageRep)
                if let processedImage = hideNotchForEachImageOfHeic(image:nsImage) {
                    if index == 0 {
                        let imageMetaData = CGImageMetadataCreateMutable()
                        let imageMetaDataTag = CGImageMetadataTagCreate("http://ns.apple.com/namespace/1.0/" as CFString,
                                                                        "apple_desktop" as CFString,
                                                                        metaDataTag.type as CFString,
                                                                        CGImageMetadataType.string,
                                                                        metaDataTag.plist as CFTypeRef)
                        let success = CGImageMetadataSetTagWithPath(imageMetaData, nil, "xmp:\(metaDataTag.type)" as CFString, imageMetaDataTag!)
                        if !success {
                            return false
                        }
                        
                        CGImageDestinationAddImageAndMetadata(imageDestination, processedImage, imageMetaData, options as CFDictionary)
                    } else {
                        CGImageDestinationAddImage(imageDestination, processedImage, options as CFDictionary)
                    }
                }
            }
        }
        
        CGImageDestinationFinalize(imageDestination)
        imageData = destinationData as Data
        let imageName = UUID().uuidString
        guard let url = saveHeicData(data:imageData, isProcessed: true, imageName: imageName) else {return false}
        let _ = saveHeicData(image: image, isProcessed: false, imageName: imageName)
        wallpaperStore?.recordSource(sourceURL, forProcessedName: url.lastPathComponent)
        let success = setDesktopImageURL(url: url)
        return success
    }
    
    private func hideNotchForEachImageOfHeic(image:NSImage) -> CGImage? {
        guard let finalCGImage = addBlackRect(on: image) else {return nil}
        return finalCGImage
    }
    
    
    
    private func hideSingleDesktopNotch(image:NSImage, sourceURL: URL) -> Bool {
        
        let finalCGImage = addBlackRect(on: image)
        
        guard let finalCGImage = finalCGImage else {
            return false
        }

        let imageName = UUID().uuidString
        guard let imageUrl = saveCGImage(finalCGImage, isProcessed: true, imageName: imageName) else {return false}
        let _ = saveImage(image, isProcessed: false, imageName: imageName)
        wallpaperStore?.recordSource(sourceURL, forProcessedName: imageUrl.lastPathComponent)
        
        return setDesktopImageURL(url:imageUrl)
    }
    
    
    private func addBlackRect(on image:NSImage) -> CGImage? {
        var screenSize:CGSize = .zero
        if let screen = getScreenWithMouse() {
            screenSize = screen.visibleFrame.size
            Logger.internalSwitch.debug("screenSize:\(screenSize.width) * \(screenSize.height)")
        }
        
        let nsscreenSize = NSSize(width: screenSize.width,
                                  height: screenSize.height)
        guard let resizeWallpaperImage = image
            .resizeMaintainingAspectRatio(withSize: nsscreenSize) else { return nil }

        var imageRect = CGRect(origin: .zero,
                               size: CGSize(width: resizeWallpaperImage.width,
                                            height: resizeWallpaperImage.height))
        guard let cgwallpaper = resizeWallpaperImage
            .cgImage(forProposedRect: &imageRect, context: nil, hints: nil) else {
            return nil
        }
        
        guard let finalWallpaper = cgwallpaper.crop(toSize: screenSize) else { return nil }

        Logger.internalSwitch.debug("notchHeight\(self.notchHeight)")
        var finalCGImage:CGImage? = nil

        if let context = createContext(size: screenSize) {
            context.draw(finalWallpaper, in: CGRect(origin: .zero, size: screenSize))
            context.setFillColor(.black)
            context.fill(CGRect(origin: CGPoint(x: 0, y: screenSize.height - notchHeight), size: CGSize(width: screenSize.width, height: notchHeight)))
            finalCGImage = context.makeImage()
        }
        return finalCGImage
    }
    
    private func setDesktopImageURL(url:URL) -> Bool {
        do {
            let workspace = NSWorkspace.shared
            guard let screen = getScreenWithMouse() else {return false}
            try workspace.setDesktopImageURL(url, for: screen, options: [:])
        } catch {
            return false
        }
        return true
    }
        
    private func saveImage(_ image:NSImage, isProcessed:Bool, imageName:String) -> URL? {
        guard let destinationURL = saveDestination(isProcessed: isProcessed, imageName: imageName, type: "jpg") else {
            return nil
        }
        if image.jpgWrite(to: destinationURL, options: .withoutOverwriting) {
            Logger.internalSwitch.debug("destinationURL:\(destinationURL)")
            return destinationURL
        }
        return nil
    }
    
    private func saveCGImage(_ image: CGImage, isProcessed:Bool, imageName:String) -> URL? {
        guard let destinationURL = saveDestination(isProcessed: isProcessed, imageName: imageName, type: "jpg") else {
            return nil
        }
        let cfdestinationURL = destinationURL as CFURL
        let destination = CGImageDestinationCreateWithURL(cfdestinationURL,  UTType.jpeg.identifier as CFString as CFString, 1, nil)
        guard let destination = destination else {return nil}
        CGImageDestinationAddImage(destination, image, nil)
        if !CGImageDestinationFinalize(destination) {
            return nil
        }
        return destinationURL as URL
    }
    
    
    private func saveHeicData(image:NSImage, isProcessed:Bool, imageName:String) -> URL? {
        guard let destinationURL = saveDestination(isProcessed: isProcessed, imageName: imageName, type: "heic") else {
            return nil
        }
        if image.heicWrite(to: destinationURL, options: .withoutOverwriting) {
            Logger.internalSwitch.debug("destinationURL:\(destinationURL)")
            return destinationURL
        }
        return nil
    }
    
    private func saveHeicData(data:Data?, isProcessed:Bool, imageName:String) -> URL? {
        guard let destinationURL = saveDestination(isProcessed: isProcessed, imageName: imageName, type: "heic") else {
            return nil
        }
        do {
            try data?.write(to: destinationURL, options: .withoutOverwriting)
            Logger.internalSwitch.debug("destinationURL:\(destinationURL)")
            return destinationURL
        } catch {
            return nil
        }
        
    }
    
    private func saveDestination(isProcessed:Bool, imageName:String, type:String) -> URL? {
        let imagePath = myAppPath?.appendingPathComponent(string: isProcessed ? "processed" : "original")
        guard let imagePath = imagePath else {return nil}
        if !FileManager.default.fileExists(atPath: imagePath) {
            do {
                try FileManager.default.createDirectory(atPath: imagePath, withIntermediateDirectories: true, attributes: nil)
            } catch {
                return nil
            }
        }
        let destinationPath = imagePath.appendingPathComponent(string: "\(imageName).\(type)")
        let destinationURL = URL(fileURLWithPath: destinationPath)
        return destinationURL
    }
    
    private func createContext(size: CGSize) -> CGContext? {
        return CGContext(data: nil,
                         width: Int(size.width),
                         height: Int(size.height),
                         bitsPerComponent: 8,
                         bytesPerRow: 0,
                         space: CGColorSpaceCreateDeviceRGB(),
                         bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }
}

struct HeicMetaDataTag {
    let type:String // solor, h24, apr
    let plist:String //base64 Property List
}
