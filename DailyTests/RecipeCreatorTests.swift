import XCTest
@testable import Daily

final class RecipeCreatorTests: XCTestCase {
    func testPlatformAndHandleFromLinks() {
        let tiktok = URL(string: "https://www.tiktok.com/@chefjohn/video/123")!
        XCTAssertEqual(CreatorPlatform.from(url: tiktok), .tiktok)
        XCTAssertEqual(RecipeCredits.handle(in: tiktok), "chefjohn")
        XCTAssertNil(RecipeCredits.handle(in: URL(string: "https://www.instagram.com/reel/ABC123/")!))
        XCTAssertEqual(RecipeCredits.handle(in: URL(string: "https://www.instagram.com/mealprepking/reel/ABC/")!), "mealprepking")
        XCTAssertEqual(RecipeCredits.handle(in: URL(string: "https://youtube.com/@bingingwithbabish")!), "bingingwithbabish")
        XCTAssertEqual(RecipeCredits.handle(in: URL(string: "https://www.seriouseats.com/best-chili")!), "seriouseats.com")
    }

    func testHandleFromInstagramPreview() {
        let text = "12K likes, 210 comments - high.protein.eats on March 3, 2025: \"Creamy chicken pasta…\""
        XCTAssertEqual(RecipeCredits.handle(inPreview: text), "high.protein.eats")
        XCTAssertNil(RecipeCredits.handle(inPreview: "Just a caption"))
    }

    func testCreditCombinesLinkPageAndAI() {
        let reel = "https://www.instagram.com/reel/ABC123/"
        let fromPage = RecipeCredits.credit(link: reel, pageHandle: "high.protein.eats", aiCreator: "Jamie Lee")
        XCTAssertEqual(fromPage, RecipeCredit(name: "Jamie Lee", handle: "high.protein.eats", platform: .instagram))
        let fromAI = RecipeCredits.credit(link: reel, pageHandle: nil, aiCreator: "@high.protein.eats")
        XCTAssertEqual(fromAI?.handle, "high.protein.eats")
        XCTAssertEqual(fromAI?.display, "@high.protein.eats")
        let pasted = RecipeCredits.credit(link: "", pageHandle: nil, aiCreator: "@cook")
        XCTAssertEqual(pasted?.platform, .instagram)
        XCTAssertNil(RecipeCredits.credit(link: "", pageHandle: nil, aiCreator: nil))
        XCTAssertEqual(RecipeCredits.cleanHandle("  @@Chef.John "), "Chef.John")
    }

    func testProfileLinksAndInitials() {
        XCTAssertEqual(RecipeCredit(name: "", handle: "cook", platform: .instagram).profileURL?.absoluteString,
                       "https://www.instagram.com/cook/")
        XCTAssertEqual(RecipeCredit(name: "", handle: "cook", platform: .tiktok).profileURL?.absoluteString,
                       "https://www.tiktok.com/@cook")
        XCTAssertEqual(RecipeCredit(name: "Jamie Lee", handle: "x", platform: .instagram).initials, "JL")
        XCTAssertEqual(RecipeCredit(name: "", handle: "high.protein", platform: .instagram).initials, "HP")
    }

    func testGroupsByCreatorMostRecipesFirst() {
        func recipe(_ name: String, _ handle: String, _ platform: CreatorPlatform = .instagram, creatorName: String = "") -> Recipe {
            let r = Recipe(name: name, servings: 2, slot: .dinner)
            r.credit = RecipeCredit(name: creatorName, handle: handle, platform: platform)
            return r
        }
        let recipes = [
            recipe("Tacos", "cook"), recipe("Pasta", "Cook", creatorName: "Jamie"), recipe("Soup", "other"),
            recipe("Ramen", "cook", .tiktok), Recipe(name: "Mine", servings: 1, slot: .lunch)
        ]
        let groups = Creators.groups(recipes)
        XCTAssertEqual(groups.count, 3)
        XCTAssertEqual(groups[0].recipes.map(\.name), ["Tacos", "Pasta"])
        XCTAssertEqual(groups[0].credit.name, "Jamie")
        XCTAssertFalse(groups.contains { $0.recipes.contains { $0.name == "Mine" } })
    }

    func testCreditLineInSharedText() {
        let credit = RecipeCredit(name: "Jamie Lee", handle: "cook", platform: .instagram)
        XCTAssertEqual(Creators.creditLine(credit), "Recipe by Jamie Lee (@cook) on Instagram")
        let text = RecipeShare.text(name: "Tacos", makes: "Makes 2", ingredients: [], steps: [], nutrition: nil,
                                    score: nil, source: "", credit: Creators.creditLine(credit))
        XCTAssertTrue(text.hasPrefix("Tacos\nRecipe by Jamie Lee"))
        XCTAssertTrue(Creators.thanks(credit: credit, recipeNames: ["A", "B", "C", "D"]).contains("@cook"))
    }
}
