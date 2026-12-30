//
//  LoadingViewController.swift
//  Flappy Bird
//
//  Created by Brandon Plank on 6/11/22.
//  Copyright © 2022 Brandon Plank & Thatcher Clough. All rights reserved.
//

import Foundation
import UIKit

class LoadingViewController: UIViewController {
    @IBOutlet weak var progressLabel: UILabel!
    @IBOutlet weak var infoLabel: UILabel!
    override func viewDidLoad() {
        super.viewDidLoad()
        print("Showing launch screen")
        infoLabel.text = """
Flappy Bird Revision \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as! String)
Copyright © 2019 - \(Calendar.current.component(.year, from: Date()))
Brandon Plank (freehelpdesk), ThatcherDev

See license for details.
"""
        progressLabel.text = "Preloading sprites"
        Assets.shared.preloadAssets()
        
        // Only the copyright notice needs the time. Not on a background queue, which
        // the system may hold back.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            self.progressLabel.text = "Done"
            let gameViewController = self.storyboard?.instantiateViewController(withIdentifier: "GameViewController") as! GameViewController
            gameViewController.modalPresentationStyle = .fullScreen
            gameViewController.modalTransitionStyle = .crossDissolve
            
            self.present(gameViewController, animated: true, completion: nil)
        }
    }
}
