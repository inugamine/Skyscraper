//
// Preprocess.js
// Mezzanine
//
// Created by inugaminé on 2026/11/21.
//


var ExtensionPreprocessingJS = (function() {
    // ==== Readability.js（mozilla/readability, Apache-2.0）ここから ====
    /*
     * Copyright (c) 2010 Arc90 Inc
     *
     * Licensed under the Apache License, Version 2.0 (the "License");
     * you may not use this file except in compliance with the License.
     * You may obtain a copy of the License at
     *
     *     http://www.apache.org/licenses/LICENSE-2.0
     *
     * Unless required by applicable law or agreed to in writing, software
     * distributed under the License is distributed on an "AS IS" BASIS,
     * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
     * See the License for the specific language governing permissions and
     * limitations under the License.
     */
    
    /*
     * This code is heavily based on Arc90's readability.js (1.7.1) script
     * available at: http://code.google.com/p/arc90labs-readability
     */
    
    /**
     * Public constructor.
     * @param {HTMLDocument} doc     The document to parse.
     * @param {Object}       options The options object.
     */
    function Readability(doc, options) {
        // In some older versions, people passed a URI as the first argument. Cope:
        if (options && options.documentElement) {
            doc = options;
            options = arguments[2];
        } else if (!doc || !doc.documentElement) {
            throw new Error(
                            "First argument to Readability constructor should be a document object."
                            );
        }
        options = options || {};
        
        this._doc = doc;
        this._docJSDOMParser = this._doc.firstChild.__JSDOMParser__;
        this._articleTitle = null;
        this._articleByline = null;
        this._articleDir = null;
        this._articleSiteName = null;
        this._attempts = [];
        this._metadata = {};
        
        // Configurable options
        this._debug = !!options.debug;
        this._maxElemsToParse =
        options.maxElemsToParse || this.DEFAULT_MAX_ELEMS_TO_PARSE;
        this._nbTopCandidates =
        options.nbTopCandidates || this.DEFAULT_N_TOP_CANDIDATES;
        this._charThreshold = options.charThreshold || this.DEFAULT_CHAR_THRESHOLD;
        this._classesToPreserve = this.CLASSES_TO_PRESERVE.concat(
                                                                  options.classesToPreserve || []
                                                                  );
        this._keepClasses = !!options.keepClasses;
        this._serializer =
        options.serializer ||
        function (el) {
            return el.innerHTML;
        };
        this._disableJSONLD = !!options.disableJSONLD;
        this._allowedVideoRegex = options.allowedVideoRegex || this.REGEXPS.videos;
        this._linkDensityModifier = options.linkDensityModifier || 0;
        
        // Start with all flags set
        this._flags =
        this.FLAG_STRIP_UNLIKELYS |
        this.FLAG_WEIGHT_CLASSES |
        this.FLAG_CLEAN_CONDITIONALLY;
        
        // Control whether log messages are sent to the console
        if (this._debug) {
            let logNode = function (node) {
                if (node.nodeType == node.TEXT_NODE) {
                    return `${node.nodeName} ("${node.textContent}")`;
                }
                let attrPairs = Array.from(node.attributes || [], function (attr) {
                    return `${attr.name}="${attr.value}"`;
                }).join(" ");
                return `<${node.localName} ${attrPairs}>`;
            };
            this.log = function () {
                if (typeof console !== "undefined") {
                    let args = Array.from(arguments, arg => {
                        if (arg && arg.nodeType == this.ELEMENT_NODE) {
                            return logNode(arg);
                        }
                        return arg;
                    });
                    args.unshift("Reader: (Readability)");
                    // eslint-disable-next-line no-console
                    console.log(...args);
                } else if (typeof dump !== "undefined") {
                    /* global dump */
                    var msg = Array.prototype.map
                    .call(arguments, function (x) {
                        return x && x.nodeName ? logNode(x) : x;
                    })
                    .join(" ");
                    dump("Reader: (Readability) " + msg + "\n");
                }
            };
        } else {
            this.log = function () {};
        }
    }
    
    Readability.prototype = {
        FLAG_STRIP_UNLIKELYS: 0x1,
        FLAG_WEIGHT_CLASSES: 0x2,
        FLAG_CLEAN_CONDITIONALLY: 0x4,
        
        // https://developer.mozilla.org/en-US/docs/Web/API/Node/nodeType
        ELEMENT_NODE: 1,
        TEXT_NODE: 3,
        
        // Max number of nodes supported by this parser. Default: 0 (no limit)
        DEFAULT_MAX_ELEMS_TO_PARSE: 0,
        
        // The number of top candidates to consider when analysing how
        // tight the competition is among candidates.
        DEFAULT_N_TOP_CANDIDATES: 5,
        
        // Element tags to score by default.
        DEFAULT_TAGS_TO_SCORE: "section,h2,h3,h4,h5,h6,p,td,pre"
        .toUpperCase()
        .split(","),
        
        // The default number of chars an article must have in order to return a result
        DEFAULT_CHAR_THRESHOLD: 500,
        
        // All of the regular expressions in use within readability.
        // Defined up here so we don't instantiate them repeatedly in loops.
        REGEXPS: {
            // NOTE: These two regular expressions are duplicated in
            // Readability-readerable.js. Please keep both copies in sync.
        unlikelyCandidates:
            /-ad-|ai2html|banner|breadcrumbs|combx|comment|community|cover-wrap|disqus|extra|footer|gdpr|header|legends|menu|related|remark|replies|rss|shoutbox|sidebar|skyscraper|social|sponsor|supplemental|ad-break|agegate|pagination|pager|popup|yom-remote/i,
            okMaybeItsACandidate: /and|article|body|column|content|main|shadow/i,
            
        positive:
            /article|body|content|entry|hentry|h-entry|main|page|pagination|post|text|blog|story/i,
        negative:
            /-ad-|hidden|^hid$| hid$| hid |^hid |banner|combx|comment|com-|contact|footer|gdpr|masthead|media|meta|outbrain|promo|related|scroll|share|shoutbox|sidebar|skyscraper|sponsor|shopping|tags|widget/i,
        extraneous:
            /print|archive|comment|discuss|e[\-]?mail|share|reply|all|login|sign|single|utility/i,
            byline: /byline|author|dateline|writtenby|p-author/i,
            replaceFonts: /<(\/?)font[^>]*>/gi,
            normalize: /\s{2,}/g,
        videos:
            /\/\/(www\.)?((dailymotion|youtube|youtube-nocookie|player\.vimeo|v\.qq)\.com|(archive|upload\.wikimedia)\.org|player\.twitch\.tv)/i,
            shareElements: /(\b|_)(share|sharedaddy)(\b|_)/i,
            nextLink: /(next|weiter|continue|>([^\|]|$)|»([^\|]|$))/i,
            prevLink: /(prev|earl|old|new|<|«)/i,
            tokenize: /\W+/g,
            whitespace: /^\s*$/,
            hasContent: /\S$/,
            hashUrl: /^#.+/,
            srcsetUrl: /(\S+)(\s+[\d.]+[xw])?(\s*(?:,|$))/g,
            b64DataUrl: /^data:\s*([^\s;,]+)\s*;\s*base64\s*,/i,
            // Commas as used in Latin, Sindhi, Chinese and various other scripts.
            // see: https://en.wikipedia.org/wiki/Comma#Comma_variants
            commas: /\u002C|\u060C|\uFE50|\uFE10|\uFE11|\u2E41|\u2E34|\u2E32|\uFF0C/g,
            // See: https://schema.org/Article
        jsonLdArticleTypes:
            /^Article|AdvertiserContentArticle|NewsArticle|AnalysisNewsArticle|AskPublicNewsArticle|BackgroundNewsArticle|OpinionNewsArticle|ReportageNewsArticle|ReviewNewsArticle|Report|SatiricalArticle|ScholarlyArticle|MedicalScholarlyArticle|SocialMediaPosting|BlogPosting|LiveBlogPosting|DiscussionForumPosting|TechArticle|APIReference$/,
            // used to see if a node's content matches words commonly used for ad blocks or loading indicators
        adWords:
            /^(ad(vertising|vertisement)?|pub(licité)?|werb(ung)?|广告|Реклама|Anuncio)$/iu,
        loadingWords:
            /^((loading|正在加载|Загрузка|chargement|cargando)(…|\.\.\.)?)$/iu,
        },
        
        UNLIKELY_ROLES: [
            "menu",
            "menubar",
            "complementary",
            "navigation",
            "alert",
            "alertdialog",
            "dialog",
        ],
        
        DIV_TO_P_ELEMS: new Set([
            "BLOCKQUOTE",
            "DL",
            "DIV",
            "IMG",
            "OL",
            "P",
            "PRE",
            "TABLE",
            "UL",
        ]),
        
        ALTER_TO_DIV_EXCEPTIONS: ["DIV", "ARTICLE", "SECTION", "P", "OL", "UL"],
        
        PRESENTATIONAL_ATTRIBUTES: [
            "align",
            "background",
            "bgcolor",
            "border",
            "cellpadding",
            "cellspacing",
            "frame",
            "hspace",
            "rules",
            "style",
            "valign",
            "vspace",
        ],
        
        DEPRECATED_SIZE_ATTRIBUTE_ELEMS: ["TABLE", "TH", "TD", "HR", "PRE"],
        
        // The commented out elements qualify as phrasing content but tend to be
        // removed by readability when put into paragraphs, so we ignore them here.
        PHRASING_ELEMS: [
            // "CANVAS", "IFRAME", "SVG", "VIDEO",
            "ABBR",
            "AUDIO",
            "B",
            "BDO",
            "BR",
            "BUTTON",
            "CITE",
            "CODE",
            "DATA",
            "DATALIST",
            "DFN",
            "EM",
            "EMBED",
            "I",
            "IMG",
            "INPUT",
            "KBD",
            "LABEL",
            "MARK",
            "MATH",
            "METER",
            "NOSCRIPT",
            "OBJECT",
            "OUTPUT",
            "PROGRESS",
            "Q",
            "RUBY",
            "SAMP",
            "SCRIPT",
            "SELECT",
            "SMALL",
            "SPAN",
            "STRONG",
            "SUB",
            "SUP",
            "TEXTAREA",
            "TIME",
            "VAR",
            "WBR",
        ],
        
        // These are the classes that readability sets itself.
        CLASSES_TO_PRESERVE: ["page"],
        
        // These are the list of HTML entities that need to be escaped.
        HTML_ESCAPE_MAP: {
            lt: "<",
            gt: ">",
            amp: "&",
            quot: '"',
            apos: "'",
        },
        
        /**
         * Run any post-process modifications to article content as necessary.
         *
         * @param Element
         * @return void
         **/
        _postProcessContent(articleContent) {
            // Readability cannot open relative uris so we convert them to absolute uris.
            this._fixRelativeUris(articleContent);
            
            this._simplifyNestedElements(articleContent);
            
            if (!this._keepClasses) {
                // Remove classes.
                this._cleanClasses(articleContent);
            }
        },
        
        /**
         * Iterates over a NodeList, calls `filterFn` for each node and removes node
         * if function returned `true`.
         *
         * If function is not passed, removes all the nodes in node list.
         *
         * @param NodeList nodeList The nodes to operate on
         * @param Function filterFn the function to use as a filter
         * @return void
         */
        _removeNodes(nodeList, filterFn) {
            // Avoid ever operating on live node lists.
            if (this._docJSDOMParser && nodeList._isLiveNodeList) {
                throw new Error("Do not pass live node lists to _removeNodes");
            }
            for (var i = nodeList.length - 1; i >= 0; i--) {
                var node = nodeList[i];
                var parentNode = node.parentNode;
                if (parentNode) {
                    if (!filterFn || filterFn.call(this, node, i, nodeList)) {
                        parentNode.removeChild(node);
                    }
                }
            }
        },
        
        /**
         * Iterates over a NodeList, and calls _setNodeTag for each node.
         *
         * @param NodeList nodeList The nodes to operate on
         * @param String newTagName the new tag name to use
         * @return void
         */
        _replaceNodeTags(nodeList, newTagName) {
            // Avoid ever operating on live node lists.
            if (this._docJSDOMParser && nodeList._isLiveNodeList) {
                throw new Error("Do not pass live node lists to _replaceNodeTags");
            }
            for (const node of nodeList) {
                this._setNodeTag(node, newTagName);
            }
        },
        
        /**
         * Iterate over a NodeList, which doesn't natively fully implement the Array
         * interface.
         *
         * For convenience, the current object context is applied to the provided
         * iterate function.
         *
         * @param  NodeList nodeList The NodeList.
         * @param  Function fn       The iterate function.
         * @return void
         */
        _forEachNode(nodeList, fn) {
            Array.prototype.forEach.call(nodeList, fn, this);
        },
        
        /**
         * Iterate over a NodeList, and return the first node that passes
         * the supplied test function
         *
         * For convenience, the current object context is applied to the provided
         * test function.
         *
         * @param  NodeList nodeList The NodeList.
         * @param  Function fn       The test function.
         * @return void
         */
        _findNode(nodeList, fn) {
            return Array.prototype.find.call(nodeList, fn, this);
        },
        
        /**
         * Iterate over a NodeList, return true if any of the provided iterate
         * function calls returns true, false otherwise.
         *
         * For convenience, the current object context is applied to the
         * provided iterate function.
         *
         * @param  NodeList nodeList The NodeList.
         * @param  Function fn       The iterate function.
         * @return Boolean
         */
        _someNode(nodeList, fn) {
            return Array.prototype.some.call(nodeList, fn, this);
        },
        
        /**
         * Iterate over a NodeList, return true if all of the provided iterate
         * function calls return true, false otherwise.
         *
         * For convenience, the current object context is applied to the
         * provided iterate function.
         *
         * @param  NodeList nodeList The NodeList.
         * @param  Function fn       The iterate function.
         * @return Boolean
         */
        _everyNode(nodeList, fn) {
            return Array.prototype.every.call(nodeList, fn, this);
        },
        
        _getAllNodesWithTag(node, tagNames) {
            if (node.querySelectorAll) {
                return node.querySelectorAll(tagNames.join(","));
            }
            return [].concat.apply(
                                   [],
                                   tagNames.map(function (tag) {
                                       var collection = node.getElementsByTagName(tag);
                                       return Array.isArray(collection) ? collection : Array.from(collection);
                                   })
                                   );
        },
        
        /**
         * Removes the class="" attribute from every element in the given
         * subtree, except those that match CLASSES_TO_PRESERVE and
         * the classesToPreserve array from the options object.
         *
         * @param Element
         * @return void
         */
        _cleanClasses(node) {
            var classesToPreserve = this._classesToPreserve;
            var className = (node.getAttribute("class") || "")
            .split(/\s+/)
            .filter(cls => classesToPreserve.includes(cls))
            .join(" ");
            
            if (className) {
                node.setAttribute("class", className);
            } else {
                node.removeAttribute("class");
            }
            
            for (node = node.firstElementChild; node; node = node.nextElementSibling) {
                this._cleanClasses(node);
            }
        },
        
        /**
         * Tests whether a string is a URL or not.
         *
         * @param {string} str The string to test
         * @return {boolean} true if str is a URL, false if not
         */
        _isUrl(str) {
            try {
                new URL(str);
                return true;
            } catch {
                return false;
            }
        },
        /**
         * Converts each <a> and <img> uri in the given element to an absolute URI,
         * ignoring #ref URIs.
         *
         * @param Element
         * @return void
         */
        _fixRelativeUris(articleContent) {
            var baseURI = this._doc.baseURI;
            var documentURI = this._doc.documentURI;
            function toAbsoluteURI(uri) {
                // Leave hash links alone if the base URI matches the document URI:
                if (baseURI == documentURI && uri.charAt(0) == "#") {
                    return uri;
                }
                
                // Otherwise, resolve against base URI:
                try {
                    return new URL(uri, baseURI).href;
                } catch (ex) {
                    // Something went wrong, just return the original:
                }
                return uri;
            }
            
            var links = this._getAllNodesWithTag(articleContent, ["a"]);
            this._forEachNode(links, function (link) {
                var href = link.getAttribute("href");
                if (href) {
                    // Remove links with javascript: URIs, since
                    // they won't work after scripts have been removed from the page.
                    if (href.indexOf("javascript:") === 0) {
                        // if the link only contains simple text content, it can be converted to a text node
                        if (
                            link.childNodes.length === 1 &&
                            link.childNodes[0].nodeType === this.TEXT_NODE
                            ) {
                                var text = this._doc.createTextNode(link.textContent);
                                link.parentNode.replaceChild(text, link);
                            } else {
                                // if the link has multiple children, they should all be preserved
                                var container = this._doc.createElement("span");
                                while (link.firstChild) {
                                    container.appendChild(link.firstChild);
                                }
                                link.parentNode.replaceChild(container, link);
                            }
                    } else {
                        link.setAttribute("href", toAbsoluteURI(href));
                    }
                }
            });
            
            var medias = this._getAllNodesWithTag(articleContent, [
                "img",
                "picture",
                "figure",
                "video",
                "audio",
                "source",
            ]);
            
            this._forEachNode(medias, function (media) {
                var src = media.getAttribute("src");
                var poster = media.getAttribute("poster");
                var srcset = media.getAttribute("srcset");
                
                if (src) {
                    media.setAttribute("src", toAbsoluteURI(src));
                }
                
                if (poster) {
                    media.setAttribute("poster", toAbsoluteURI(poster));
                }
                
                if (srcset) {
                    var newSrcset = srcset.replace(
                                                   this.REGEXPS.srcsetUrl,
                                                   function (_, p1, p2, p3) {
                                                       return toAbsoluteURI(p1) + (p2 || "") + p3;
                                                   }
                                                   );
                    
                    media.setAttribute("srcset", newSrcset);
                }
            });
        },
        
        _simplifyNestedElements(articleContent) {
            var node = articleContent;
            
            while (node) {
                if (
                    node.parentNode &&
                    ["DIV", "SECTION"].includes(node.tagName) &&
                    !(node.id && node.id.startsWith("readability"))
                    ) {
                        if (this._isElementWithoutContent(node)) {
                            node = this._removeAndGetNext(node);
                            continue;
                        } else if (
                                   this._hasSingleTagInsideElement(node, "DIV") ||
                                   this._hasSingleTagInsideElement(node, "SECTION")
                                   ) {
                                       var child = node.children[0];
                                       for (var i = 0; i < node.attributes.length; i++) {
                                           child.setAttributeNode(node.attributes[i].cloneNode());
                                       }
                                       node.parentNode.replaceChild(child, node);
                                       node = child;
                                       continue;
                                   }
                    }
                
                node = this._getNextNode(node);
            }
        },
        
        /**
         * Get the article title as an H1.
         *
         * @return string
         **/
        _getArticleTitle() {
            var doc = this._doc;
            var curTitle = "";
            var origTitle = "";
            
            try {
                curTitle = origTitle = doc.title.trim();
                
                // If they had an element with id "title" in their HTML
                if (typeof curTitle !== "string") {
                    curTitle = origTitle = this._getInnerText(
                                                              doc.getElementsByTagName("title")[0]
                                                              );
                }
            } catch (e) {
                /* ignore exceptions setting the title. */
            }
            
            var titleHadHierarchicalSeparators = false;
            function wordCount(str) {
                return str.split(/\s+/).length;
            }
            
            // If there's a separator in the title, first remove the final part
            if (/ [\|\-\\\/>»] /.test(curTitle)) {
                titleHadHierarchicalSeparators = / [\\\/>»] /.test(curTitle);
                let allSeparators = Array.from(origTitle.matchAll(/ [\|\-\\\/>»] /gi));
                curTitle = origTitle.substring(0, allSeparators.pop().index);
                
                // If the resulting title is too short, remove the first part instead:
                if (wordCount(curTitle) < 3) {
                    curTitle = origTitle.replace(/^[^\|\-\\\/>»]*[\|\-\\\/>»]/gi, "");
                }
            } else if (curTitle.includes(": ")) {
                // Check if we have an heading containing this exact string, so we
                // could assume it's the full title.
                var headings = this._getAllNodesWithTag(doc, ["h1", "h2"]);
                var trimmedTitle = curTitle.trim();
                var match = this._someNode(headings, function (heading) {
                    return heading.textContent.trim() === trimmedTitle;
                });
                
                // If we don't, let's extract the title out of the original title string.
                if (!match) {
                    curTitle = origTitle.substring(origTitle.lastIndexOf(":") + 1);
                    
                    // If the title is now too short, try the first colon instead:
                    if (wordCount(curTitle) < 3) {
                        curTitle = origTitle.substring(origTitle.indexOf(":") + 1);
                        // But if we have too many words before the colon there's something weird
                        // with the titles and the H tags so let's just use the original title instead
                    } else if (wordCount(origTitle.substr(0, origTitle.indexOf(":"))) > 5) {
                        curTitle = origTitle;
                    }
                }
            } else if (curTitle.length > 150 || curTitle.length < 15) {
                var hOnes = doc.getElementsByTagName("h1");
                
                if (hOnes.length === 1) {
                    curTitle = this._getInnerText(hOnes[0]);
                }
            }
            
            curTitle = curTitle.trim().replace(this.REGEXPS.normalize, " ");
            // If we now have 4 words or fewer as our title, and either no
            // 'hierarchical' separators (\, /, > or ») were found in the original
            // title or we decreased the number of words by more than 1 word, use
            // the original title.
            var curTitleWordCount = wordCount(curTitle);
            if (
                curTitleWordCount <= 4 &&
                (!titleHadHierarchicalSeparators ||
                 curTitleWordCount !=
                 wordCount(origTitle.replace(/[\|\-\\\/>»]+/g, "")) - 1)
                ) {
                    curTitle = origTitle;
                }
            
            return curTitle;
        },
        
        /**
         * Prepare the HTML document for readability to scrape it.
         * This includes things like stripping javascript, CSS, and handling terrible markup.
         *
         * @return void
         **/
        _prepDocument() {
            var doc = this._doc;
            
            // Remove all style tags in head
            this._removeNodes(this._getAllNodesWithTag(doc, ["style"]));
            
            if (doc.body) {
                this._replaceBrs(doc.body);
            }
            
            this._replaceNodeTags(this._getAllNodesWithTag(doc, ["font"]), "SPAN");
        },
        
        /**
         * Finds the next node, starting from the given node, and ignoring
         * whitespace in between. If the given node is an element, the same node is
         * returned.
         */
        _nextNode(node) {
            var next = node;
            while (
                   next &&
                   next.nodeType != this.ELEMENT_NODE &&
                   this.REGEXPS.whitespace.test(next.textContent)
                   ) {
                       next = next.nextSibling;
                   }
            return next;
        },
        
        /**
         * Replaces 2 or more successive <br> elements with a single <p>.
         * Whitespace between <br> elements are ignored. For example:
         *   <div>foo<br>bar<br> <br><br>abc</div>
         * will become:
         *   <div>foo<br>bar<p>abc</p></div>
         */
        _replaceBrs(elem) {
            this._forEachNode(this._getAllNodesWithTag(elem, ["br"]), function (br) {
                var next = br.nextSibling;
                
                // Whether 2 or more <br> elements have been found and replaced with a
                // <p> block.
                var replaced = false;
                
                // If we find a <br> chain, remove the <br>s until we hit another node
                // or non-whitespace. This leaves behind the first <br> in the chain
                // (which will be replaced with a <p> later).
                while ((next = this._nextNode(next)) && next.tagName == "BR") {
                    replaced = true;
                    var brSibling = next.nextSibling;
                    next.remove();
                    next = brSibling;
                }
                
                // If we removed a <br> chain, replace the remaining <br> with a <p>. Add
                // all sibling nodes as children of the <p> until we hit another <br>
                // chain.
                if (replaced) {
                    var p = this._doc.createElement("p");
                    br.parentNode.replaceChild(p, br);
                    
                    next = p.nextSibling;
                    while (next) {
                        // If we've hit another <br><br>, we're done adding children to this <p>.
                        if (next.tagName == "BR") {
                            var nextElem = this._nextNode(next.nextSibling);
                            if (nextElem && nextElem.tagName == "BR") {
                                break;
                            }
                        }
                        
                        if (!this._isPhrasingContent(next)) {
                            break;
                        }
                        
                        // Otherwise, make this node a child of the new <p>.
                        var sibling = next.nextSibling;
                        p.appendChild(next);
                        next = sibling;
                    }
                    
                    while (p.lastChild && this._isWhitespace(p.lastChild)) {
                        p.lastChild.remove();
                    }
                    
                    if (p.parentNode.tagName === "P") {
                        this._setNodeTag(p.parentNode, "DIV");
                    }
                }
            });
        },
        
        _setNodeTag(node, tag) {
            this.log("_setNodeTag", node, tag);
            if (this._docJSDOMParser) {
                node.localName = tag.toLowerCase();
                node.tagName = tag.toUpperCase();
                return node;
            }
            
            var replacement = node.ownerDocument.createElement(tag);
            while (node.firstChild) {
                replacement.appendChild(node.firstChild);
            }
            node.parentNode.replaceChild(replacement, node);
            if (node.readability) {
                replacement.readability = node.readability;
            }
            
            for (var i = 0; i < node.attributes.length; i++) {
                replacement.setAttributeNode(node.attributes[i].cloneNode());
            }
            return replacement;
        },
        
        /**
         * Prepare the article node for display. Clean out any inline styles,
         * iframes, forms, strip extraneous <p> tags, etc.
         *
         * @param Element
         * @return void
         **/
        _prepArticle(articleContent) {
            this._cleanStyles(articleContent);
            
            // Check for data tables before we continue, to avoid removing items in
            // those tables, which will often be isolated even though they're
            // visually linked to other content-ful elements (text, images, etc.).
            this._markDataTables(articleContent);
            
            this._fixLazyImages(articleContent);
            
            // Clean out junk from the article content
            this._cleanConditionally(articleContent, "form");
            this._cleanConditionally(articleContent, "fieldset");
            this._clean(articleContent, "object");
            this._clean(articleContent, "embed");
            this._clean(articleContent, "footer");
            this._clean(articleContent, "link");
            this._clean(articleContent, "aside");
            
            // Clean out elements with little content that have "share" in their id/class combinations from final top candidates,
            // which means we don't remove the top candidates even they have "share".
            
            var shareElementThreshold = this.DEFAULT_CHAR_THRESHOLD;
            
            this._forEachNode(articleContent.children, function (topCandidate) {
                this._cleanMatchedNodes(topCandidate, function (node, matchString) {
                    return (
                            this.REGEXPS.shareElements.test(matchString) &&
                            node.textContent.length < shareElementThreshold
                            );
                });
            });
            
            this._clean(articleContent, "iframe");
            this._clean(articleContent, "input");
            this._clean(articleContent, "textarea");
            this._clean(articleContent, "select");
            this._clean(articleContent, "button");
            this._cleanHeaders(articleContent);
            
            // Do these last as the previous stuff may have removed junk
            // that will affect these
            this._cleanConditionally(articleContent, "table");
            this._cleanConditionally(articleContent, "ul");
            this._cleanConditionally(articleContent, "div");
            
            // replace H1 with H2 as H1 should be only title that is displayed separately
            this._replaceNodeTags(
                                  this._getAllNodesWithTag(articleContent, ["h1"]),
                                  "h2"
                                  );
            
            // Remove extra paragraphs
            this._removeNodes(
                              this._getAllNodesWithTag(articleContent, ["p"]),
                              function (paragraph) {
                                  // At this point, nasty iframes have been removed; only embedded video
                                  // ones remain.
                                  var contentElementCount = this._getAllNodesWithTag(paragraph, [
                                      "img",
                                      "embed",
                                      "object",
                                      "iframe",
                                  ]).length;
                                  return (
                                          contentElementCount === 0 && !this._getInnerText(paragraph, false)
                                          );
                              }
                              );
            
            this._forEachNode(
                              this._getAllNodesWithTag(articleContent, ["br"]),
                              function (br) {
                                  var next = this._nextNode(br.nextSibling);
                                  if (next && next.tagName == "P") {
                                      br.remove();
                                  }
                              }
                              );
            
            // Remove single-cell tables
            this._forEachNode(
                              this._getAllNodesWithTag(articleContent, ["table"]),
                              function (table) {
                                  var tbody = this._hasSingleTagInsideElement(table, "TBODY")
                                  ? table.firstElementChild
                                  : table;
                                  if (this._hasSingleTagInsideElement(tbody, "TR")) {
                                      var row = tbody.firstElementChild;
                                      if (this._hasSingleTagInsideElement(row, "TD")) {
                                          var cell = row.firstElementChild;
                                          cell = this._setNodeTag(
                                                                  cell,
                                                                  this._everyNode(cell.childNodes, this._isPhrasingContent)
                                                                  ? "P"
                                                                  : "DIV"
                                                                  );
                                          table.parentNode.replaceChild(cell, table);
                                      }
                                  }
                              }
                              );
        },
        
        /**
         * Initialize a node with the readability object. Also checks the
         * className/id for special names to add to its score.
         *
         * @param Element
         * @return void
         **/
        _initializeNode(node) {
            node.readability = { contentScore: 0 };
            
            switch (node.tagName) {
                case "DIV":
                    node.readability.contentScore += 5;
                    break;
                    
                case "PRE":
                case "TD":
                case "BLOCKQUOTE":
                    node.readability.contentScore += 3;
                    break;
                    
                case "ADDRESS":
                case "OL":
                case "UL":
                case "DL":
                case "DD":
                case "DT":
                case "LI":
                case "FORM":
                    node.readability.contentScore -= 3;
                    break;
                    
                case "H1":
                case "H2":
                case "H3":
                case "H4":
                case "H5":
                case "H6":
                case "TH":
                    node.readability.contentScore -= 5;
                    break;
            }
            
            node.readability.contentScore += this._getClassWeight(node);
        },
        
        _removeAndGetNext(node) {
            var nextNode = this._getNextNode(node, true);
            node.remove();
            return nextNode;
        },
        
        /**
         * Traverse the DOM from node to node, starting at the node passed in.
         * Pass true for the second parameter to indicate this node itself
         * (and its kids) are going away, and we want the next node over.
         *
         * Calling this in a loop will traverse the DOM depth-first.
         *
         * @param {Element} node
         * @param {boolean} ignoreSelfAndKids
         * @return {Element}
         */
        _getNextNode(node, ignoreSelfAndKids) {
            // First check for kids if those aren't being ignored
            if (!ignoreSelfAndKids && node.firstElementChild) {
                return node.firstElementChild;
            }
            // Then for siblings...
            if (node.nextElementSibling) {
                return node.nextElementSibling;
            }
            // And finally, move up the parent chain *and* find a sibling
            // (because this is depth-first traversal, we will have already
            // seen the parent nodes themselves).
            do {
                node = node.parentNode;
            } while (node && !node.nextElementSibling);
            return node && node.nextElementSibling;
        },
        
        // compares second text to first one
        // 1 = same text, 0 = completely different text
        // works the way that it splits both texts into words and then finds words that are unique in second text
        // the result is given by the lower length of unique parts
        _textSimilarity(textA, textB) {
            var tokensA = textA
            .toLowerCase()
            .split(this.REGEXPS.tokenize)
            .filter(Boolean);
            var tokensB = textB
            .toLowerCase()
            .split(this.REGEXPS.tokenize)
            .filter(Boolean);
            if (!tokensA.length || !tokensB.length) {
                return 0;
            }
            var uniqTokensB = tokensB.filter(token => !tokensA.includes(token));
            var distanceB = uniqTokensB.join(" ").length / tokensB.join(" ").length;
            return 1 - distanceB;
        },
        
        /**
         * Checks whether an element node contains a valid byline
         *
         * @param node {Element}
         * @param matchString {string}
         * @return boolean
         */
        _isValidByline(node, matchString) {
            var rel = node.getAttribute("rel");
            var itemprop = node.getAttribute("itemprop");
            var bylineLength = node.textContent.trim().length;
            
            return (
                    (rel === "author" ||
                     (itemprop && itemprop.includes("author")) ||
                     this.REGEXPS.byline.test(matchString)) &&
                    !!bylineLength &&
                    bylineLength < 100
                    );
        },
        
        _getNodeAncestors(node, maxDepth) {
            maxDepth = maxDepth || 0;
            var i = 0,
            ancestors = [];
            while (node.parentNode) {
                ancestors.push(node.parentNode);
                if (maxDepth && ++i === maxDepth) {
                    break;
                }
                node = node.parentNode;
            }
            return ancestors;
        },
        
        /***
         * grabArticle - Using a variety of metrics (content score, classname, element types), find the content that is
         *         most likely to be the stuff a user wants to read. Then return it wrapped up in a div.
         *
         * @param page a document to run upon. Needs to be a full document, complete with body.
         * @return Element
         **/
        /* eslint-disable-next-line complexity */
        _grabArticle(page) {
            this.log("**** grabArticle ****");
            var doc = this._doc;
            var isPaging = page !== null;
            page = page ? page : this._doc.body;
            
            // We can't grab an article if we don't have a page!
            if (!page) {
                this.log("No body found in document. Abort.");
                return null;
            }
            
            var pageCacheHtml = page.innerHTML;
            
            while (true) {
                this.log("Starting grabArticle loop");
                var stripUnlikelyCandidates = this._flagIsActive(
                                                                 this.FLAG_STRIP_UNLIKELYS
                                                                 );
                
                // First, node prepping. Trash nodes that look cruddy (like ones with the
                // class name "comment", etc), and turn divs into P tags where they have been
                // used inappropriately (as in, where they contain no other block level elements.)
                var elementsToScore = [];
                var node = this._doc.documentElement;
                
                let shouldRemoveTitleHeader = true;
                
                while (node) {
                    if (node.tagName === "HTML") {
                        this._articleLang = node.getAttribute("lang");
                    }
                    
                    var matchString = node.className + " " + node.id;
                    
                    if (!this._isProbablyVisible(node)) {
                        this.log("Removing hidden node - " + matchString);
                        node = this._removeAndGetNext(node);
                        continue;
                    }
                    
                    // User is not able to see elements applied with both "aria-modal = true" and "role = dialog"
                    if (
                        node.getAttribute("aria-modal") == "true" &&
                        node.getAttribute("role") == "dialog"
                        ) {
                            node = this._removeAndGetNext(node);
                            continue;
                        }
                    
                    // If we don't have a byline yet check to see if this node is a byline; if it is store the byline and remove the node.
                    if (
                        !this._articleByline &&
                        !this._metadata.byline &&
                        this._isValidByline(node, matchString)
                        ) {
                            // Find child node matching [itemprop="name"] and use that if it exists for a more accurate author name byline
                            var endOfSearchMarkerNode = this._getNextNode(node, true);
                            var next = this._getNextNode(node);
                            var itemPropNameNode = null;
                            while (next && next != endOfSearchMarkerNode) {
                                var itemprop = next.getAttribute("itemprop");
                                if (itemprop && itemprop.includes("name")) {
                                    itemPropNameNode = next;
                                    break;
                                } else {
                                    next = this._getNextNode(next);
                                }
                            }
                            this._articleByline = (itemPropNameNode ?? node).textContent.trim();
                            node = this._removeAndGetNext(node);
                            continue;
                        }
                    
                    if (shouldRemoveTitleHeader && this._headerDuplicatesTitle(node)) {
                        this.log(
                                 "Removing header: ",
                                 node.textContent.trim(),
                                 this._articleTitle.trim()
                                 );
                        shouldRemoveTitleHeader = false;
                        node = this._removeAndGetNext(node);
                        continue;
                    }
                    
                    // Remove unlikely candidates
                    if (stripUnlikelyCandidates) {
                        if (
                            this.REGEXPS.unlikelyCandidates.test(matchString) &&
                            !this.REGEXPS.okMaybeItsACandidate.test(matchString) &&
                            !this._hasAncestorTag(node, "table") &&
                            !this._hasAncestorTag(node, "code") &&
                            node.tagName !== "BODY" &&
                            node.tagName !== "A"
                            ) {
                                this.log("Removing unlikely candidate - " + matchString);
                                node = this._removeAndGetNext(node);
                                continue;
                            }
                        
                        if (this.UNLIKELY_ROLES.includes(node.getAttribute("role"))) {
                            this.log(
                                     "Removing content with role " +
                                     node.getAttribute("role") +
                                     " - " +
                                     matchString
                                     );
                            node = this._removeAndGetNext(node);
                            continue;
                        }
                    }
                    
                    // Remove DIV, SECTION, and HEADER nodes without any content(e.g. text, image, video, or iframe).
                    if (
                        (node.tagName === "DIV" ||
                         node.tagName === "SECTION" ||
                         node.tagName === "HEADER" ||
                         node.tagName === "H1" ||
                         node.tagName === "H2" ||
                         node.tagName === "H3" ||
                         node.tagName === "H4" ||
                         node.tagName === "H5" ||
                         node.tagName === "H6") &&
                        this._isElementWithoutContent(node)
                        ) {
                            node = this._removeAndGetNext(node);
                            continue;
                        }
                    
                    if (this.DEFAULT_TAGS_TO_SCORE.includes(node.tagName)) {
                        elementsToScore.push(node);
                    }
                    
                    // Turn all divs that don't have children block level elements into p's
                    if (node.tagName === "DIV") {
                        // Put phrasing content into paragraphs.
                        var p = null;
                        var childNode = node.firstChild;
                        while (childNode) {
                            var nextSibling = childNode.nextSibling;
                            if (this._isPhrasingContent(childNode)) {
                                if (p !== null) {
                                    p.appendChild(childNode);
                                } else if (!this._isWhitespace(childNode)) {
                                    p = doc.createElement("p");
                                    node.replaceChild(p, childNode);
                                    p.appendChild(childNode);
                                }
                            } else if (p !== null) {
                                while (p.lastChild && this._isWhitespace(p.lastChild)) {
                                    p.lastChild.remove();
                                }
                                p = null;
                            }
                            childNode = nextSibling;
                        }
                        
                        // Sites like http://mobile.slate.com encloses each paragraph with a DIV
                        // element. DIVs with only a P element inside and no text content can be
                        // safely converted into plain P elements to avoid confusing the scoring
                        // algorithm with DIVs with are, in practice, paragraphs.
                        if (
                            this._hasSingleTagInsideElement(node, "P") &&
                            this._getLinkDensity(node) < 0.25
                            ) {
                                var newNode = node.children[0];
                                node.parentNode.replaceChild(newNode, node);
                                node = newNode;
                                elementsToScore.push(node);
                            } else if (!this._hasChildBlockElement(node)) {
                                node = this._setNodeTag(node, "P");
                                elementsToScore.push(node);
                            }
                    }
                    node = this._getNextNode(node);
                }
                
                /**
                 * Loop through all paragraphs, and assign a score to them based on how content-y they look.
                 * Then add their score to their parent node.
                 *
                 * A score is determined by things like number of commas, class names, etc. Maybe eventually link density.
                 **/
                var candidates = [];
                this._forEachNode(elementsToScore, function (elementToScore) {
                    if (
                        !elementToScore.parentNode ||
                        typeof elementToScore.parentNode.tagName === "undefined"
                        ) {
                            return;
                        }
                    
                    // If this paragraph is less than 25 characters, don't even count it.
                    var innerText = this._getInnerText(elementToScore);
                    if (innerText.length < 25) {
                        return;
                    }
                    
                    // Exclude nodes with no ancestor.
                    var ancestors = this._getNodeAncestors(elementToScore, 5);
                    if (ancestors.length === 0) {
                        return;
                    }
                    
                    var contentScore = 0;
                    
                    // Add a point for the paragraph itself as a base.
                    contentScore += 1;
                    
                    // Add points for any commas within this paragraph.
                    contentScore += innerText.split(this.REGEXPS.commas).length;
                    
                    // For every 100 characters in this paragraph, add another point. Up to 3 points.
                    contentScore += Math.min(Math.floor(innerText.length / 100), 3);
                    
                    // Initialize and score ancestors.
                    this._forEachNode(ancestors, function (ancestor, level) {
                        if (
                            !ancestor.tagName ||
                            !ancestor.parentNode ||
                            typeof ancestor.parentNode.tagName === "undefined"
                            ) {
                                return;
                            }
                        
                        if (typeof ancestor.readability === "undefined") {
                            this._initializeNode(ancestor);
                            candidates.push(ancestor);
                        }
                        
                        // Node score divider:
                        // - parent:             1 (no division)
                        // - grandparent:        2
                        // - great grandparent+: ancestor level * 3
                        if (level === 0) {
                            var scoreDivider = 1;
                        } else if (level === 1) {
                            scoreDivider = 2;
                        } else {
                            scoreDivider = level * 3;
                        }
                        ancestor.readability.contentScore += contentScore / scoreDivider;
                    });
                });
                
                // After we've calculated scores, loop through all of the possible
                // candidate nodes we found and find the one with the highest score.
                var topCandidates = [];
                for (var c = 0, cl = candidates.length; c < cl; c += 1) {
                    var candidate = candidates[c];
                    
                    // Scale the final candidates score based on link density. Good content
                    // should have a relatively small link density (5% or less) and be mostly
                    // unaffected by this operation.
                    var candidateScore =
                    candidate.readability.contentScore *
                    (1 - this._getLinkDensity(candidate));
                    candidate.readability.contentScore = candidateScore;
                    
                    this.log("Candidate:", candidate, "with score " + candidateScore);
                    
                    for (var t = 0; t < this._nbTopCandidates; t++) {
                        var aTopCandidate = topCandidates[t];
                        
                        if (
                            !aTopCandidate ||
                            candidateScore > aTopCandidate.readability.contentScore
                            ) {
                                topCandidates.splice(t, 0, candidate);
                                if (topCandidates.length > this._nbTopCandidates) {
                                    topCandidates.pop();
                                }
                                break;
                            }
                    }
                }
                
                var topCandidate = topCandidates[0] || null;
                var neededToCreateTopCandidate = false;
                var parentOfTopCandidate;
                
                // If we still have no top candidate, just use the body as a last resort.
                // We also have to copy the body node so it is something we can modify.
                if (topCandidate === null || topCandidate.tagName === "BODY") {
                    // Move all of the page's children into topCandidate
                    topCandidate = doc.createElement("DIV");
                    neededToCreateTopCandidate = true;
                    // Move everything (not just elements, also text nodes etc.) into the container
                    // so we even include text directly in the body:
                    while (page.firstChild) {
                        this.log("Moving child out:", page.firstChild);
                        topCandidate.appendChild(page.firstChild);
                    }
                    
                    page.appendChild(topCandidate);
                    
                    this._initializeNode(topCandidate);
                } else if (topCandidate) {
                    // Find a better top candidate node if it contains (at least three) nodes which belong to `topCandidates` array
                    // and whose scores are quite closed with current `topCandidate` node.
                    var alternativeCandidateAncestors = [];
                    for (var i = 1; i < topCandidates.length; i++) {
                        if (
                            topCandidates[i].readability.contentScore /
                            topCandidate.readability.contentScore >=
                            0.75
                            ) {
                                alternativeCandidateAncestors.push(
                                                                   this._getNodeAncestors(topCandidates[i])
                                                                   );
                            }
                    }
                    var MINIMUM_TOPCANDIDATES = 3;
                    if (alternativeCandidateAncestors.length >= MINIMUM_TOPCANDIDATES) {
                        parentOfTopCandidate = topCandidate.parentNode;
                        while (parentOfTopCandidate.tagName !== "BODY") {
                            var listsContainingThisAncestor = 0;
                            for (
                                 var ancestorIndex = 0;
                                 ancestorIndex < alternativeCandidateAncestors.length &&
                                 listsContainingThisAncestor < MINIMUM_TOPCANDIDATES;
                                 ancestorIndex++
                                 ) {
                                     listsContainingThisAncestor += Number(
                                                                           alternativeCandidateAncestors[ancestorIndex].includes(
                                                                                                                                 parentOfTopCandidate
                                                                                                                                 )
                                                                           );
                                 }
                            if (listsContainingThisAncestor >= MINIMUM_TOPCANDIDATES) {
                                topCandidate = parentOfTopCandidate;
                                break;
                            }
                            parentOfTopCandidate = parentOfTopCandidate.parentNode;
                        }
                    }
                    if (!topCandidate.readability) {
                        this._initializeNode(topCandidate);
                    }
                    
                    // Because of our bonus system, parents of candidates might have scores
                    // themselves. They get half of the node. There won't be nodes with higher
                    // scores than our topCandidate, but if we see the score going *up* in the first
                    // few steps up the tree, that's a decent sign that there might be more content
                    // lurking in other places that we want to unify in. The sibling stuff
                    // below does some of that - but only if we've looked high enough up the DOM
                    // tree.
                    parentOfTopCandidate = topCandidate.parentNode;
                    var lastScore = topCandidate.readability.contentScore;
                    // The scores shouldn't get too low.
                    var scoreThreshold = lastScore / 3;
                    while (parentOfTopCandidate.tagName !== "BODY") {
                        if (!parentOfTopCandidate.readability) {
                            parentOfTopCandidate = parentOfTopCandidate.parentNode;
                            continue;
                        }
                        var parentScore = parentOfTopCandidate.readability.contentScore;
                        if (parentScore < scoreThreshold) {
                            break;
                        }
                        if (parentScore > lastScore) {
                            // Alright! We found a better parent to use.
                            topCandidate = parentOfTopCandidate;
                            break;
                        }
                        lastScore = parentOfTopCandidate.readability.contentScore;
                        parentOfTopCandidate = parentOfTopCandidate.parentNode;
                    }
                    
                    // If the top candidate is the only child, use parent instead. This will help sibling
                    // joining logic when adjacent content is actually located in parent's sibling node.
                    parentOfTopCandidate = topCandidate.parentNode;
                    while (
                           parentOfTopCandidate.tagName != "BODY" &&
                           parentOfTopCandidate.children.length == 1
                           ) {
                               topCandidate = parentOfTopCandidate;
                               parentOfTopCandidate = topCandidate.parentNode;
                           }
                    if (!topCandidate.readability) {
                        this._initializeNode(topCandidate);
                    }
                }
                
                // Now that we have the top candidate, look through its siblings for content
                // that might also be related. Things like preambles, content split by ads
                // that we removed, etc.
                var articleContent = doc.createElement("DIV");
                if (isPaging) {
                    articleContent.id = "readability-content";
                }
                
                var siblingScoreThreshold = Math.max(
                                                     10,
                                                     topCandidate.readability.contentScore * 0.2
                                                     );
                // Keep potential top candidate's parent node to try to get text direction of it later.
                parentOfTopCandidate = topCandidate.parentNode;
                var siblings = parentOfTopCandidate.children;
                
                for (var s = 0, sl = siblings.length; s < sl; s++) {
                    var sibling = siblings[s];
                    var append = false;
                    
                    this.log(
                             "Looking at sibling node:",
                             sibling,
                             sibling.readability
                             ? "with score " + sibling.readability.contentScore
                             : ""
                             );
                    this.log(
                             "Sibling has score",
                             sibling.readability ? sibling.readability.contentScore : "Unknown"
                             );
                    
                    if (sibling === topCandidate) {
                        append = true;
                    } else {
                        var contentBonus = 0;
                        
                        // Give a bonus if sibling nodes and top candidates have the example same classname
                        if (
                            sibling.className === topCandidate.className &&
                            topCandidate.className !== ""
                            ) {
                                contentBonus += topCandidate.readability.contentScore * 0.2;
                            }
                        
                        if (
                            sibling.readability &&
                            sibling.readability.contentScore + contentBonus >=
                            siblingScoreThreshold
                            ) {
                                append = true;
                            } else if (sibling.nodeName === "P") {
                                var linkDensity = this._getLinkDensity(sibling);
                                var nodeContent = this._getInnerText(sibling);
                                var nodeLength = nodeContent.length;
                                
                                if (nodeLength > 80 && linkDensity < 0.25) {
                                    append = true;
                                } else if (
                                           nodeLength < 80 &&
                                           nodeLength > 0 &&
                                           linkDensity === 0 &&
                                           nodeContent.search(/\.( |$)/) !== -1
                                           ) {
                                               append = true;
                                           }
                            }
                    }
                    
                    if (append) {
                        this.log("Appending node:", sibling);
                        
                        if (!this.ALTER_TO_DIV_EXCEPTIONS.includes(sibling.nodeName)) {
                            // We have a node that isn't a common block level element, like a form or td tag.
                            // Turn it into a div so it doesn't get filtered out later by accident.
                            this.log("Altering sibling:", sibling, "to div.");
                            
                            sibling = this._setNodeTag(sibling, "DIV");
                        }
                        
                        articleContent.appendChild(sibling);
                        // Fetch children again to make it compatible
                        // with DOM parsers without live collection support.
                        siblings = parentOfTopCandidate.children;
                        // siblings is a reference to the children array, and
                        // sibling is removed from the array when we call appendChild().
                        // As a result, we must revisit this index since the nodes
                        // have been shifted.
                        s -= 1;
                        sl -= 1;
                    }
                }
                
                if (this._debug) {
                    this.log("Article content pre-prep: " + articleContent.innerHTML);
                }
                // So we have all of the content that we need. Now we clean it up for presentation.
                this._prepArticle(articleContent);
                if (this._debug) {
                    this.log("Article content post-prep: " + articleContent.innerHTML);
                }
                
                if (neededToCreateTopCandidate) {
                    // We already created a fake div thing, and there wouldn't have been any siblings left
                    // for the previous loop, so there's no point trying to create a new div, and then
                    // move all the children over. Just assign IDs and class names here. No need to append
                    // because that already happened anyway.
                    topCandidate.id = "readability-page-1";
                    topCandidate.className = "page";
                } else {
                    var div = doc.createElement("DIV");
                    div.id = "readability-page-1";
                    div.className = "page";
                    while (articleContent.firstChild) {
                        div.appendChild(articleContent.firstChild);
                    }
                    articleContent.appendChild(div);
                }
                
                if (this._debug) {
                    this.log("Article content after paging: " + articleContent.innerHTML);
                }
                
                var parseSuccessful = true;
                
                // Now that we've gone through the full algorithm, check to see if
                // we got any meaningful content. If we didn't, we may need to re-run
                // grabArticle with different flags set. This gives us a higher likelihood of
                // finding the content, and the sieve approach gives us a higher likelihood of
                // finding the -right- content.
                var textLength = this._getInnerText(articleContent, true).length;
                if (textLength < this._charThreshold) {
                    parseSuccessful = false;
                    // eslint-disable-next-line no-unsanitized/property
                    page.innerHTML = pageCacheHtml;
                    
                    this._attempts.push({
                        articleContent,
                        textLength,
                    });
                    
                    if (this._flagIsActive(this.FLAG_STRIP_UNLIKELYS)) {
                        this._removeFlag(this.FLAG_STRIP_UNLIKELYS);
                    } else if (this._flagIsActive(this.FLAG_WEIGHT_CLASSES)) {
                        this._removeFlag(this.FLAG_WEIGHT_CLASSES);
                    } else if (this._flagIsActive(this.FLAG_CLEAN_CONDITIONALLY)) {
                        this._removeFlag(this.FLAG_CLEAN_CONDITIONALLY);
                    } else {
                        // No luck after removing flags, just return the longest text we found during the different loops
                        this._attempts.sort(function (a, b) {
                            return b.textLength - a.textLength;
                        });
                        
                        // But first check if we actually have something
                        if (!this._attempts[0].textLength) {
                            return null;
                        }
                        
                        articleContent = this._attempts[0].articleContent;
                        parseSuccessful = true;
                    }
                }
                
                if (parseSuccessful) {
                    // Find out text direction from ancestors of final top candidate.
                    var ancestors = [parentOfTopCandidate, topCandidate].concat(
                                                                                this._getNodeAncestors(parentOfTopCandidate)
                                                                                );
                    this._someNode(ancestors, function (ancestor) {
                        if (!ancestor.tagName) {
                            return false;
                        }
                        var articleDir = ancestor.getAttribute("dir");
                        if (articleDir) {
                            this._articleDir = articleDir;
                            return true;
                        }
                        return false;
                    });
                    return articleContent;
                }
            }
        },
        
        /**
         * Converts some of the common HTML entities in string to their corresponding characters.
         *
         * @param str {string} - a string to unescape.
         * @return string without HTML entity.
         */
        _unescapeHtmlEntities(str) {
            if (!str) {
                return str;
            }
            
            var htmlEscapeMap = this.HTML_ESCAPE_MAP;
            return str
            .replace(/&(quot|amp|apos|lt|gt);/g, function (_, tag) {
                return htmlEscapeMap[tag];
            })
            .replace(/&#(?:x([0-9a-f]+)|([0-9]+));/gi, function (_, hex, numStr) {
                var num = parseInt(hex || numStr, hex ? 16 : 10);
                
                // these character references are replaced by a conforming HTML parser
                if (num == 0 || num > 0x10ffff || (num >= 0xd800 && num <= 0xdfff)) {
                    num = 0xfffd;
                }
                
                return String.fromCodePoint(num);
            });
        },
        
        /**
         * Try to extract metadata from JSON-LD object.
         * For now, only Schema.org objects of type Article or its subtypes are supported.
         * @return Object with any metadata that could be extracted (possibly none)
         */
        _getJSONLD(doc) {
            var scripts = this._getAllNodesWithTag(doc, ["script"]);
            
            var metadata;
            
            this._forEachNode(scripts, function (jsonLdElement) {
                if (
                    !metadata &&
                    jsonLdElement.getAttribute("type") === "application/ld+json"
                    ) {
                        try {
                            // Strip CDATA markers if present
                            var content = jsonLdElement.textContent.replace(
                                                                            /^\s*<!\[CDATA\[|\]\]>\s*$/g,
                                                                            ""
                                                                            );
                            var parsed = JSON.parse(content);
                            
                            if (Array.isArray(parsed)) {
                                parsed = parsed.find(it => {
                                    return (
                                            it["@type"] &&
                                            it["@type"].match(this.REGEXPS.jsonLdArticleTypes)
                                            );
                                });
                                if (!parsed) {
                                    return;
                                }
                            }
                            
                            var schemaDotOrgRegex = /^https?\:\/\/schema\.org\/?$/;
                            var matches =
                            (typeof parsed["@context"] === "string" &&
                             parsed["@context"].match(schemaDotOrgRegex)) ||
                            (typeof parsed["@context"] === "object" &&
                             typeof parsed["@context"]["@vocab"] == "string" &&
                             parsed["@context"]["@vocab"].match(schemaDotOrgRegex));
                            
                            if (!matches) {
                                return;
                            }
                            
                            if (!parsed["@type"] && Array.isArray(parsed["@graph"])) {
                                parsed = parsed["@graph"].find(it => {
                                    return (it["@type"] || "").match(this.REGEXPS.jsonLdArticleTypes);
                                });
                            }
                            
                            if (
                                !parsed ||
                                !parsed["@type"] ||
                                !parsed["@type"].match(this.REGEXPS.jsonLdArticleTypes)
                                ) {
                                    return;
                                }
                            
                            metadata = {};
                            
                            if (
                                typeof parsed.name === "string" &&
                                typeof parsed.headline === "string" &&
                                parsed.name !== parsed.headline
                                ) {
                                    // we have both name and headline element in the JSON-LD. They should both be the same but some websites like aktualne.cz
                                    // put their own name into "name" and the article title to "headline" which confuses Readability. So we try to check if either
                                    // "name" or "headline" closely matches the html title, and if so, use that one. If not, then we use "name" by default.
                                    
                                    var title = this._getArticleTitle();
                                    var nameMatches = this._textSimilarity(parsed.name, title) > 0.75;
                                    var headlineMatches =
                                    this._textSimilarity(parsed.headline, title) > 0.75;
                                    
                                    if (headlineMatches && !nameMatches) {
                                        metadata.title = parsed.headline;
                                    } else {
                                        metadata.title = parsed.name;
                                    }
                                } else if (typeof parsed.name === "string") {
                                    metadata.title = parsed.name.trim();
                                } else if (typeof parsed.headline === "string") {
                                    metadata.title = parsed.headline.trim();
                                }
                            if (parsed.author) {
                                if (typeof parsed.author.name === "string") {
                                    metadata.byline = parsed.author.name.trim();
                                } else if (
                                           Array.isArray(parsed.author) &&
                                           parsed.author[0] &&
                                           typeof parsed.author[0].name === "string"
                                           ) {
                                               metadata.byline = parsed.author
                                               .filter(function (author) {
                                                   return author && typeof author.name === "string";
                                               })
                                               .map(function (author) {
                                                   return author.name.trim();
                                               })
                                               .join(", ");
                                           }
                            }
                            if (typeof parsed.description === "string") {
                                metadata.excerpt = parsed.description.trim();
                            }
                            if (parsed.publisher && typeof parsed.publisher.name === "string") {
                                metadata.siteName = parsed.publisher.name.trim();
                            }
                            if (typeof parsed.datePublished === "string") {
                                metadata.datePublished = parsed.datePublished.trim();
                            }
                        } catch (err) {
                            this.log(err.message);
                        }
                    }
            });
            return metadata ? metadata : {};
        },
        
        /**
         * Attempts to get excerpt and byline metadata for the article.
         *
         * @param {Object} jsonld — object containing any metadata that
         * could be extracted from JSON-LD object.
         *
         * @return Object with optional "excerpt" and "byline" properties
         */
        _getArticleMetadata(jsonld) {
            var metadata = {};
            var values = {};
            var metaElements = this._doc.getElementsByTagName("meta");
            
            // property is a space-separated list of values
            var propertyPattern =
            /\s*(article|dc|dcterm|og|twitter)\s*:\s*(author|creator|description|published_time|title|site_name)\s*/gi;
            
            // name is a single value
            var namePattern =
            /^\s*(?:(dc|dcterm|og|twitter|parsely|weibo:(article|webpage))\s*[-\.:]\s*)?(author|creator|pub-date|description|title|site_name)\s*$/i;
            
            // Find description tags.
            this._forEachNode(metaElements, function (element) {
                var elementName = element.getAttribute("name");
                var elementProperty = element.getAttribute("property");
                var content = element.getAttribute("content");
                if (!content) {
                    return;
                }
                var matches = null;
                var name = null;
                
                if (elementProperty) {
                    matches = elementProperty.match(propertyPattern);
                    if (matches) {
                        // Convert to lowercase, and remove any whitespace
                        // so we can match below.
                        name = matches[0].toLowerCase().replace(/\s/g, "");
                        // multiple authors
                        values[name] = content.trim();
                    }
                }
                if (!matches && elementName && namePattern.test(elementName)) {
                    name = elementName;
                    if (content) {
                        // Convert to lowercase, remove any whitespace, and convert dots
                        // to colons so we can match below.
                        name = name.toLowerCase().replace(/\s/g, "").replace(/\./g, ":");
                        values[name] = content.trim();
                    }
                }
            });
            
            // get title
            metadata.title =
            jsonld.title ||
            values["dc:title"] ||
            values["dcterm:title"] ||
            values["og:title"] ||
            values["weibo:article:title"] ||
            values["weibo:webpage:title"] ||
            values.title ||
            values["twitter:title"] ||
            values["parsely-title"];
            
            if (!metadata.title) {
                metadata.title = this._getArticleTitle();
            }
            
            const articleAuthor =
            typeof values["article:author"] === "string" &&
            !this._isUrl(values["article:author"])
            ? values["article:author"]
            : undefined;
            
            // get author
            metadata.byline =
            jsonld.byline ||
            values["dc:creator"] ||
            values["dcterm:creator"] ||
            values.author ||
            values["parsely-author"] ||
            articleAuthor;
            
            // get description
            metadata.excerpt =
            jsonld.excerpt ||
            values["dc:description"] ||
            values["dcterm:description"] ||
            values["og:description"] ||
            values["weibo:article:description"] ||
            values["weibo:webpage:description"] ||
            values.description ||
            values["twitter:description"];
            
            // get site name
            metadata.siteName = jsonld.siteName || values["og:site_name"];
            
            // get article published time
            metadata.publishedTime =
            jsonld.datePublished ||
            values["article:published_time"] ||
            values["parsely-pub-date"] ||
            null;
            
            // in many sites the meta value is escaped with HTML entities,
            // so here we need to unescape it
            metadata.title = this._unescapeHtmlEntities(metadata.title);
            metadata.byline = this._unescapeHtmlEntities(metadata.byline);
            metadata.excerpt = this._unescapeHtmlEntities(metadata.excerpt);
            metadata.siteName = this._unescapeHtmlEntities(metadata.siteName);
            metadata.publishedTime = this._unescapeHtmlEntities(metadata.publishedTime);
            
            return metadata;
        },
        
        /**
         * Check if node is image, or if node contains exactly only one image
         * whether as a direct child or as its descendants.
         *
         * @param Element
         **/
        _isSingleImage(node) {
            while (node) {
                if (node.tagName === "IMG") {
                    return true;
                }
                if (node.children.length !== 1 || node.textContent.trim() !== "") {
                    return false;
                }
                node = node.children[0];
            }
            return false;
        },
        
        /**
         * Find all <noscript> that are located after <img> nodes, and which contain only one
         * <img> element. Replace the first image with the image from inside the <noscript> tag,
         * and remove the <noscript> tag. This improves the quality of the images we use on
         * some sites (e.g. Medium).
         *
         * @param Element
         **/
        _unwrapNoscriptImages(doc) {
            // Find img without source or attributes that might contains image, and remove it.
            // This is done to prevent a placeholder img is replaced by img from noscript in next step.
            var imgs = Array.from(doc.getElementsByTagName("img"));
            this._forEachNode(imgs, function (img) {
                for (var i = 0; i < img.attributes.length; i++) {
                    var attr = img.attributes[i];
                    switch (attr.name) {
                        case "src":
                        case "srcset":
                        case "data-src":
                        case "data-srcset":
                            return;
                    }
                    
                    if (/\.(jpg|jpeg|png|webp)/i.test(attr.value)) {
                        return;
                    }
                }
                
                img.remove();
            });
            
            // Next find noscript and try to extract its image
            var noscripts = Array.from(doc.getElementsByTagName("noscript"));
            this._forEachNode(noscripts, function (noscript) {
                // Parse content of noscript and make sure it only contains image
                if (!this._isSingleImage(noscript)) {
                    return;
                }
                var tmp = doc.createElement("div");
                // We're running in the document context, and using unmodified
                // document contents, so doing this should be safe.
                // (Also we heavily discourage people from allowing script to
                // run at all in this document...)
                // eslint-disable-next-line no-unsanitized/property
                tmp.innerHTML = noscript.innerHTML;
                
                // If noscript has previous sibling and it only contains image,
                // replace it with noscript content. However we also keep old
                // attributes that might contains image.
                var prevElement = noscript.previousElementSibling;
                if (prevElement && this._isSingleImage(prevElement)) {
                    var prevImg = prevElement;
                    if (prevImg.tagName !== "IMG") {
                        prevImg = prevElement.getElementsByTagName("img")[0];
                    }
                    
                    var newImg = tmp.getElementsByTagName("img")[0];
                    for (var i = 0; i < prevImg.attributes.length; i++) {
                        var attr = prevImg.attributes[i];
                        if (attr.value === "") {
                            continue;
                        }
                        
                        if (
                            attr.name === "src" ||
                            attr.name === "srcset" ||
                            /\.(jpg|jpeg|png|webp)/i.test(attr.value)
                            ) {
                                if (newImg.getAttribute(attr.name) === attr.value) {
                                    continue;
                                }
                                
                                var attrName = attr.name;
                                if (newImg.hasAttribute(attrName)) {
                                    attrName = "data-old-" + attrName;
                                }
                                
                                newImg.setAttribute(attrName, attr.value);
                            }
                    }
                    
                    noscript.parentNode.replaceChild(tmp.firstElementChild, prevElement);
                }
            });
        },
        
        /**
         * Removes script tags from the document.
         *
         * @param Element
         **/
        _removeScripts(doc) {
            this._removeNodes(this._getAllNodesWithTag(doc, ["script", "noscript"]));
        },
        
        /**
         * Check if this node has only whitespace and a single element with given tag
         * Returns false if the DIV node contains non-empty text nodes
         * or if it contains no element with given tag or more than 1 element.
         *
         * @param Element
         * @param string tag of child element
         **/
        _hasSingleTagInsideElement(element, tag) {
            // There should be exactly 1 element child with given tag
            if (element.children.length != 1 || element.children[0].tagName !== tag) {
                return false;
            }
            
            // And there should be no text nodes with real content
            return !this._someNode(element.childNodes, function (node) {
                return (
                        node.nodeType === this.TEXT_NODE &&
                        this.REGEXPS.hasContent.test(node.textContent)
                        );
            });
        },
        
        _isElementWithoutContent(node) {
            return (
                    node.nodeType === this.ELEMENT_NODE &&
                    !node.textContent.trim().length &&
                    (!node.children.length ||
                     node.children.length ==
                     node.getElementsByTagName("br").length +
                     node.getElementsByTagName("hr").length)
                    );
        },
        
        /**
         * Determine whether element has any children block level elements.
         *
         * @param Element
         */
        _hasChildBlockElement(element) {
            return this._someNode(element.childNodes, function (node) {
                return (
                        this.DIV_TO_P_ELEMS.has(node.tagName) ||
                        this._hasChildBlockElement(node)
                        );
            });
        },
        
        /***
         * Determine if a node qualifies as phrasing content.
         * https://developer.mozilla.org/en-US/docs/Web/Guide/HTML/Content_categories#Phrasing_content
         **/
        _isPhrasingContent(node) {
            return (
                    node.nodeType === this.TEXT_NODE ||
                    this.PHRASING_ELEMS.includes(node.tagName) ||
                    ((node.tagName === "A" ||
                      node.tagName === "DEL" ||
                      node.tagName === "INS") &&
                     this._everyNode(node.childNodes, this._isPhrasingContent))
                    );
        },
        
        _isWhitespace(node) {
            return (
                    (node.nodeType === this.TEXT_NODE &&
                     node.textContent.trim().length === 0) ||
                    (node.nodeType === this.ELEMENT_NODE && node.tagName === "BR")
                    );
        },
        
        /**
         * Get the inner text of a node - cross browser compatibly.
         * This also strips out any excess whitespace to be found.
         *
         * @param Element
         * @param Boolean normalizeSpaces (default: true)
         * @return string
         **/
        _getInnerText(e, normalizeSpaces) {
            normalizeSpaces =
            typeof normalizeSpaces === "undefined" ? true : normalizeSpaces;
            var textContent = e.textContent.trim();
            
            if (normalizeSpaces) {
                return textContent.replace(this.REGEXPS.normalize, " ");
            }
            return textContent;
        },
        
        /**
         * Get the number of times a string s appears in the node e.
         *
         * @param Element
         * @param string - what to split on. Default is ","
         * @return number (integer)
         **/
        _getCharCount(e, s) {
            s = s || ",";
            return this._getInnerText(e).split(s).length - 1;
        },
        
        /**
         * Remove the style attribute on every e and under.
         * TODO: Test if getElementsByTagName(*) is faster.
         *
         * @param Element
         * @return void
         **/
        _cleanStyles(e) {
            if (!e || e.tagName.toLowerCase() === "svg") {
                return;
            }
            
            // Remove `style` and deprecated presentational attributes
            for (var i = 0; i < this.PRESENTATIONAL_ATTRIBUTES.length; i++) {
                e.removeAttribute(this.PRESENTATIONAL_ATTRIBUTES[i]);
            }
            
            if (this.DEPRECATED_SIZE_ATTRIBUTE_ELEMS.includes(e.tagName)) {
                e.removeAttribute("width");
                e.removeAttribute("height");
            }
            
            var cur = e.firstElementChild;
            while (cur !== null) {
                this._cleanStyles(cur);
                cur = cur.nextElementSibling;
            }
        },
        
        /**
         * Get the density of links as a percentage of the content
         * This is the amount of text that is inside a link divided by the total text in the node.
         *
         * @param Element
         * @return number (float)
         **/
        _getLinkDensity(element) {
            var textLength = this._getInnerText(element).length;
            if (textLength === 0) {
                return 0;
            }
            
            var linkLength = 0;
            
            // XXX implement _reduceNodeList?
            this._forEachNode(element.getElementsByTagName("a"), function (linkNode) {
                var href = linkNode.getAttribute("href");
                var coefficient = href && this.REGEXPS.hashUrl.test(href) ? 0.3 : 1;
                linkLength += this._getInnerText(linkNode).length * coefficient;
            });
            
            return linkLength / textLength;
        },
        
        /**
         * Get an elements class/id weight. Uses regular expressions to tell if this
         * element looks good or bad.
         *
         * @param Element
         * @return number (Integer)
         **/
        _getClassWeight(e) {
            if (!this._flagIsActive(this.FLAG_WEIGHT_CLASSES)) {
                return 0;
            }
            
            var weight = 0;
            
            // Look for a special classname
            if (typeof e.className === "string" && e.className !== "") {
                if (this.REGEXPS.negative.test(e.className)) {
                    weight -= 25;
                }
                
                if (this.REGEXPS.positive.test(e.className)) {
                    weight += 25;
                }
            }
            
            // Look for a special ID
            if (typeof e.id === "string" && e.id !== "") {
                if (this.REGEXPS.negative.test(e.id)) {
                    weight -= 25;
                }
                
                if (this.REGEXPS.positive.test(e.id)) {
                    weight += 25;
                }
            }
            
            return weight;
        },
        
        /**
         * Clean a node of all elements of type "tag".
         * (Unless it's a youtube/vimeo video. People love movies.)
         *
         * @param Element
         * @param string tag to clean
         * @return void
         **/
        _clean(e, tag) {
            var isEmbed = ["object", "embed", "iframe"].includes(tag);
            
            this._removeNodes(this._getAllNodesWithTag(e, [tag]), function (element) {
                // Allow youtube and vimeo videos through as people usually want to see those.
                if (isEmbed) {
                    // First, check the elements attributes to see if any of them contain youtube or vimeo
                    for (var i = 0; i < element.attributes.length; i++) {
                        if (this._allowedVideoRegex.test(element.attributes[i].value)) {
                            return false;
                        }
                    }
                    
                    // For embed with <object> tag, check inner HTML as well.
                    if (
                        element.tagName === "object" &&
                        this._allowedVideoRegex.test(element.innerHTML)
                        ) {
                            return false;
                        }
                }
                
                return true;
            });
        },
        
        /**
         * Check if a given node has one of its ancestor tag name matching the
         * provided one.
         * @param  HTMLElement node
         * @param  String      tagName
         * @param  Number      maxDepth
         * @param  Function    filterFn a filter to invoke to determine whether this node 'counts'
         * @return Boolean
         */
        _hasAncestorTag(node, tagName, maxDepth, filterFn) {
            maxDepth = maxDepth || 3;
            tagName = tagName.toUpperCase();
            var depth = 0;
            while (node.parentNode) {
                if (maxDepth > 0 && depth > maxDepth) {
                    return false;
                }
                if (
                    node.parentNode.tagName === tagName &&
                    (!filterFn || filterFn(node.parentNode))
                    ) {
                        return true;
                    }
                node = node.parentNode;
                depth++;
            }
            return false;
        },
        
        /**
         * Return an object indicating how many rows and columns this table has.
         */
        _getRowAndColumnCount(table) {
            var rows = 0;
            var columns = 0;
            var trs = table.getElementsByTagName("tr");
            for (var i = 0; i < trs.length; i++) {
                var rowspan = trs[i].getAttribute("rowspan") || 0;
                if (rowspan) {
                    rowspan = parseInt(rowspan, 10);
                }
                rows += rowspan || 1;
                
                // Now look for column-related info
                var columnsInThisRow = 0;
                var cells = trs[i].getElementsByTagName("td");
                for (var j = 0; j < cells.length; j++) {
                    var colspan = cells[j].getAttribute("colspan") || 0;
                    if (colspan) {
                        colspan = parseInt(colspan, 10);
                    }
                    columnsInThisRow += colspan || 1;
                }
                columns = Math.max(columns, columnsInThisRow);
            }
            return { rows, columns };
        },
        
        /**
         * Look for 'data' (as opposed to 'layout') tables, for which we use
         * similar checks as
         * https://searchfox.org/mozilla-central/rev/f82d5c549f046cb64ce5602bfd894b7ae807c8f8/accessible/generic/TableAccessible.cpp#19
         */
        _markDataTables(root) {
            var tables = root.getElementsByTagName("table");
            for (var i = 0; i < tables.length; i++) {
                var table = tables[i];
                var role = table.getAttribute("role");
                if (role == "presentation") {
                    table._readabilityDataTable = false;
                    continue;
                }
                var datatable = table.getAttribute("datatable");
                if (datatable == "0") {
                    table._readabilityDataTable = false;
                    continue;
                }
                var summary = table.getAttribute("summary");
                if (summary) {
                    table._readabilityDataTable = true;
                    continue;
                }
                
                var caption = table.getElementsByTagName("caption")[0];
                if (caption && caption.childNodes.length) {
                    table._readabilityDataTable = true;
                    continue;
                }
                
                // If the table has a descendant with any of these tags, consider a data table:
                var dataTableDescendants = ["col", "colgroup", "tfoot", "thead", "th"];
                var descendantExists = function (tag) {
                    return !!table.getElementsByTagName(tag)[0];
                };
                if (dataTableDescendants.some(descendantExists)) {
                    this.log("Data table because found data-y descendant");
                    table._readabilityDataTable = true;
                    continue;
                }
                
                // Nested tables indicate a layout table:
                if (table.getElementsByTagName("table")[0]) {
                    table._readabilityDataTable = false;
                    continue;
                }
                
                var sizeInfo = this._getRowAndColumnCount(table);
                
                if (sizeInfo.columns == 1 || sizeInfo.rows == 1) {
                    // single colum/row tables are commonly used for page layout purposes.
                    table._readabilityDataTable = false;
                    continue;
                }
                
                if (sizeInfo.rows >= 10 || sizeInfo.columns > 4) {
                    table._readabilityDataTable = true;
                    continue;
                }
                // Now just go by size entirely:
                table._readabilityDataTable = sizeInfo.rows * sizeInfo.columns > 10;
            }
        },
        
        /* convert images and figures that have properties like data-src into images that can be loaded without JS */
        _fixLazyImages(root) {
            this._forEachNode(
                              this._getAllNodesWithTag(root, ["img", "picture", "figure"]),
                              function (elem) {
                                  // In some sites (e.g. Kotaku), they put 1px square image as base64 data uri in the src attribute.
                                  // So, here we check if the data uri is too short, just might as well remove it.
                                  if (elem.src && this.REGEXPS.b64DataUrl.test(elem.src)) {
                                      // Make sure it's not SVG, because SVG can have a meaningful image in under 133 bytes.
                                      var parts = this.REGEXPS.b64DataUrl.exec(elem.src);
                                      if (parts[1] === "image/svg+xml") {
                                          return;
                                      }
                                      
                                      // Make sure this element has other attributes which contains image.
                                      // If it doesn't, then this src is important and shouldn't be removed.
                                      var srcCouldBeRemoved = false;
                                      for (var i = 0; i < elem.attributes.length; i++) {
                                          var attr = elem.attributes[i];
                                          if (attr.name === "src") {
                                              continue;
                                          }
                                          
                                          if (/\.(jpg|jpeg|png|webp)/i.test(attr.value)) {
                                              srcCouldBeRemoved = true;
                                              break;
                                          }
                                      }
                                      
                                      // Here we assume if image is less than 100 bytes (or 133 after encoded to base64)
                                      // it will be too small, therefore it might be placeholder image.
                                      if (srcCouldBeRemoved) {
                                          var b64starts = parts[0].length;
                                          var b64length = elem.src.length - b64starts;
                                          if (b64length < 133) {
                                              elem.removeAttribute("src");
                                          }
                                      }
                                  }
                                  
                                  // also check for "null" to work around https://github.com/jsdom/jsdom/issues/2580
                                  if (
                                      (elem.src || (elem.srcset && elem.srcset != "null")) &&
                                      !elem.className.toLowerCase().includes("lazy")
                                      ) {
                                          return;
                                      }
                                  
                                  for (var j = 0; j < elem.attributes.length; j++) {
                                      attr = elem.attributes[j];
                                      if (
                                          attr.name === "src" ||
                                          attr.name === "srcset" ||
                                          attr.name === "alt"
                                          ) {
                                              continue;
                                          }
                                      var copyTo = null;
                                      if (/\.(jpg|jpeg|png|webp)\s+\d/.test(attr.value)) {
                                          copyTo = "srcset";
                                      } else if (/^\s*\S+\.(jpg|jpeg|png|webp)\S*\s*$/.test(attr.value)) {
                                          copyTo = "src";
                                      }
                                      if (copyTo) {
                                          //if this is an img or picture, set the attribute directly
                                          if (elem.tagName === "IMG" || elem.tagName === "PICTURE") {
                                              elem.setAttribute(copyTo, attr.value);
                                          } else if (
                                                     elem.tagName === "FIGURE" &&
                                                     !this._getAllNodesWithTag(elem, ["img", "picture"]).length
                                                     ) {
                                                         //if the item is a <figure> that does not contain an image or picture, create one and place it inside the figure
                                                         //see the nytimes-3 testcase for an example
                                                         var img = this._doc.createElement("img");
                                                         img.setAttribute(copyTo, attr.value);
                                                         elem.appendChild(img);
                                                     }
                                      }
                                  }
                              }
                              );
        },
        
        _getTextDensity(e, tags) {
            var textLength = this._getInnerText(e, true).length;
            if (textLength === 0) {
                return 0;
            }
            var childrenLength = 0;
            var children = this._getAllNodesWithTag(e, tags);
            this._forEachNode(
                              children,
                              child => (childrenLength += this._getInnerText(child, true).length)
                              );
            return childrenLength / textLength;
        },
        
        /**
         * Clean an element of all tags of type "tag" if they look fishy.
         * "Fishy" is an algorithm based on content length, classnames, link density, number of images & embeds, etc.
         *
         * @return void
         **/
        _cleanConditionally(e, tag) {
            if (!this._flagIsActive(this.FLAG_CLEAN_CONDITIONALLY)) {
                return;
            }
            
            // Gather counts for other typical elements embedded within.
            // Traverse backwards so we can remove nodes at the same time
            // without effecting the traversal.
            //
            // TODO: Consider taking into account original contentScore here.
            this._removeNodes(this._getAllNodesWithTag(e, [tag]), function (node) {
                // First check if this node IS data table, in which case don't remove it.
                var isDataTable = function (t) {
                    return t._readabilityDataTable;
                };
                
                var isList = tag === "ul" || tag === "ol";
                if (!isList) {
                    var listLength = 0;
                    var listNodes = this._getAllNodesWithTag(node, ["ul", "ol"]);
                    this._forEachNode(
                                      listNodes,
                                      list => (listLength += this._getInnerText(list).length)
                                      );
                    isList = listLength / this._getInnerText(node).length > 0.9;
                }
                
                if (tag === "table" && isDataTable(node)) {
                    return false;
                }
                
                // Next check if we're inside a data table, in which case don't remove it as well.
                if (this._hasAncestorTag(node, "table", -1, isDataTable)) {
                    return false;
                }
                
                if (this._hasAncestorTag(node, "code")) {
                    return false;
                }
                
                // keep element if it has a data tables
                if (
                    [...node.getElementsByTagName("table")].some(
                                                                 tbl => tbl._readabilityDataTable
                                                                 )
                    ) {
                        return false;
                    }
                
                var weight = this._getClassWeight(node);
                
                this.log("Cleaning Conditionally", node);
                
                var contentScore = 0;
                
                if (weight + contentScore < 0) {
                    return true;
                }
                
                if (this._getCharCount(node, ",") < 10) {
                    // If there are not very many commas, and the number of
                    // non-paragraph elements is more than paragraphs or other
                    // ominous signs, remove the element.
                    var p = node.getElementsByTagName("p").length;
                    var img = node.getElementsByTagName("img").length;
                    var li = node.getElementsByTagName("li").length - 100;
                    var input = node.getElementsByTagName("input").length;
                    var headingDensity = this._getTextDensity(node, [
                        "h1",
                        "h2",
                        "h3",
                        "h4",
                        "h5",
                        "h6",
                    ]);
                    
                    var embedCount = 0;
                    var embeds = this._getAllNodesWithTag(node, [
                        "object",
                        "embed",
                        "iframe",
                    ]);
                    
                    for (var i = 0; i < embeds.length; i++) {
                        // If this embed has attribute that matches video regex, don't delete it.
                        for (var j = 0; j < embeds[i].attributes.length; j++) {
                            if (this._allowedVideoRegex.test(embeds[i].attributes[j].value)) {
                                return false;
                            }
                        }
                        
                        // For embed with <object> tag, check inner HTML as well.
                        if (
                            embeds[i].tagName === "object" &&
                            this._allowedVideoRegex.test(embeds[i].innerHTML)
                            ) {
                                return false;
                            }
                        
                        embedCount++;
                    }
                    
                    var innerText = this._getInnerText(node);
                    
                    // toss any node whose inner text contains nothing but suspicious words
                    if (
                        this.REGEXPS.adWords.test(innerText) ||
                        this.REGEXPS.loadingWords.test(innerText)
                        ) {
                            return true;
                        }
                    
                    var contentLength = innerText.length;
                    var linkDensity = this._getLinkDensity(node);
                    var textishTags = ["SPAN", "LI", "TD"].concat(
                                                                  Array.from(this.DIV_TO_P_ELEMS)
                                                                  );
                    var textDensity = this._getTextDensity(node, textishTags);
                    var isFigureChild = this._hasAncestorTag(node, "figure");
                    
                    // apply shadiness checks, then check for exceptions
                    const shouldRemoveNode = () => {
                        const errs = [];
                        if (!isFigureChild && img > 1 && p / img < 0.5) {
                            errs.push(`Bad p to img ratio (img=${img}, p=${p})`);
                        }
                        if (!isList && li > p) {
                            errs.push(`Too many li's outside of a list. (li=${li} > p=${p})`);
                        }
                        if (input > Math.floor(p / 3)) {
                            errs.push(`Too many inputs per p. (input=${input}, p=${p})`);
                        }
                        if (
                            !isList &&
                            !isFigureChild &&
                            headingDensity < 0.9 &&
                            contentLength < 25 &&
                            (img === 0 || img > 2) &&
                            linkDensity > 0
                            ) {
                                errs.push(
                                          `Suspiciously short. (headingDensity=${headingDensity}, img=${img}, linkDensity=${linkDensity})`
                                          );
                            }
                        if (
                            !isList &&
                            weight < 25 &&
                            linkDensity > 0.2 + this._linkDensityModifier
                            ) {
                                errs.push(
                                          `Low weight and a little linky. (linkDensity=${linkDensity})`
                                          );
                            }
                        if (weight >= 25 && linkDensity > 0.5 + this._linkDensityModifier) {
                            errs.push(
                                      `High weight and mostly links. (linkDensity=${linkDensity})`
                                      );
                        }
                        if ((embedCount === 1 && contentLength < 75) || embedCount > 1) {
                            errs.push(
                                      `Suspicious embed. (embedCount=${embedCount}, contentLength=${contentLength})`
                                      );
                        }
                        if (img === 0 && textDensity === 0) {
                            errs.push(
                                      `No useful content. (img=${img}, textDensity=${textDensity})`
                                      );
                        }
                        
                        if (errs.length) {
                            this.log("Checks failed", errs);
                            return true;
                        }
                        
                        return false;
                    };
                    
                    var haveToRemove = shouldRemoveNode();
                    
                    // Allow simple lists of images to remain in pages
                    if (isList && haveToRemove) {
                        for (var x = 0; x < node.children.length; x++) {
                            let child = node.children[x];
                            // Don't filter in lists with li's that contain more than one child
                            if (child.children.length > 1) {
                                return haveToRemove;
                            }
                        }
                        let li_count = node.getElementsByTagName("li").length;
                        // Only allow the list to remain if every li contains an image
                        if (img == li_count) {
                            return false;
                        }
                    }
                    return haveToRemove;
                }
                return false;
            });
        },
        
        /**
         * Clean out elements that match the specified conditions
         *
         * @param Element
         * @param Function determines whether a node should be removed
         * @return void
         **/
        _cleanMatchedNodes(e, filter) {
            var endOfSearchMarkerNode = this._getNextNode(e, true);
            var next = this._getNextNode(e);
            while (next && next != endOfSearchMarkerNode) {
                if (filter.call(this, next, next.className + " " + next.id)) {
                    next = this._removeAndGetNext(next);
                } else {
                    next = this._getNextNode(next);
                }
            }
        },
        
        /**
         * Clean out spurious headers from an Element.
         *
         * @param Element
         * @return void
         **/
        _cleanHeaders(e) {
            let headingNodes = this._getAllNodesWithTag(e, ["h1", "h2"]);
            this._removeNodes(headingNodes, function (node) {
                let shouldRemove = this._getClassWeight(node) < 0;
                if (shouldRemove) {
                    this.log("Removing header with low class weight:", node);
                }
                return shouldRemove;
            });
        },
        
        /**
         * Check if this node is an H1 or H2 element whose content is mostly
         * the same as the article title.
         *
         * @param Element  the node to check.
         * @return boolean indicating whether this is a title-like header.
         */
        _headerDuplicatesTitle(node) {
            if (node.tagName != "H1" && node.tagName != "H2") {
                return false;
            }
            var heading = this._getInnerText(node, false);
            this.log("Evaluating similarity of header:", heading, this._articleTitle);
            return this._textSimilarity(this._articleTitle, heading) > 0.75;
        },
        
        _flagIsActive(flag) {
            return (this._flags & flag) > 0;
        },
        
        _removeFlag(flag) {
            this._flags = this._flags & ~flag;
        },
        
        _isProbablyVisible(node) {
            // Have to null-check node.style and node.className.includes to deal with SVG and MathML nodes.
            return (
                    (!node.style || node.style.display != "none") &&
                    (!node.style || node.style.visibility != "hidden") &&
                    !node.hasAttribute("hidden") &&
                    //check for "fallback-image" so that wikimedia math images are displayed
                    (!node.hasAttribute("aria-hidden") ||
                     node.getAttribute("aria-hidden") != "true" ||
                     (node.className &&
                      node.className.includes &&
                      node.className.includes("fallback-image")))
                    );
        },
        
        /**
         * Runs readability.
         *
         * Workflow:
         *  1. Prep the document by removing script tags, css, etc.
         *  2. Build readability's DOM tree.
         *  3. Grab the article content from the current dom tree.
         *  4. Replace the current DOM tree with the new one.
         *  5. Read peacefully.
         *
         * @return void
         **/
        parse() {
            // Avoid parsing too large documents, as per configuration option
            if (this._maxElemsToParse > 0) {
                var numTags = this._doc.getElementsByTagName("*").length;
                if (numTags > this._maxElemsToParse) {
                    throw new Error(
                                    "Aborting parsing document; " + numTags + " elements found"
                                    );
                }
            }
            
            // Unwrap image from noscript
            this._unwrapNoscriptImages(this._doc);
            
            // Extract JSON-LD metadata before removing scripts
            var jsonLd = this._disableJSONLD ? {} : this._getJSONLD(this._doc);
            
            // Remove script tags from the document.
            this._removeScripts(this._doc);
            
            this._prepDocument();
            
            var metadata = this._getArticleMetadata(jsonLd);
            this._metadata = metadata;
            this._articleTitle = metadata.title;
            
            var articleContent = this._grabArticle();
            if (!articleContent) {
                return null;
            }
            
            this.log("Grabbed: " + articleContent.innerHTML);
            
            this._postProcessContent(articleContent);
            
            // If we haven't found an excerpt in the article's metadata, use the article's
            // first paragraph as the excerpt. This is used for displaying a preview of
            // the article's content.
            if (!metadata.excerpt) {
                var paragraphs = articleContent.getElementsByTagName("p");
                if (paragraphs.length) {
                    metadata.excerpt = paragraphs[0].textContent.trim();
                }
            }
            
            var textContent = articleContent.textContent;
            return {
                title: this._articleTitle,
                byline: metadata.byline || this._articleByline,
                dir: this._articleDir,
                lang: this._articleLang,
                content: this._serializer(articleContent),
                textContent,
                length: textContent.length,
                excerpt: metadata.excerpt,
                siteName: metadata.siteName || this._articleSiteName,
                publishedTime: metadata.publishedTime,
            };
        },
    };
    
    if (typeof module === "object") {
        /* eslint-disable-next-line no-redeclare */
        /* global module */
        module.exports = Readability;
    }
    // ==== Readability.js ここまで ====
    // ==== Readability-readerable.js（mozilla/readability, Apache-2.0）ここから ====
    /*
     * Copyright (c) 2010 Arc90 Inc
     *
     * Licensed under the Apache License, Version 2.0 (the "License");
     * you may not use this file except in compliance with the License.
     * You may obtain a copy of the License at
     *
     *     http://www.apache.org/licenses/LICENSE-2.0
     *
     * Unless required by applicable law or agreed to in writing, software
     * distributed under the License is distributed on an "AS IS" BASIS,
     * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
     * See the License for the specific language governing permissions and
     * limitations under the License.
     */
    
    /*
     * This code is heavily based on Arc90's readability.js (1.7.1) script
     * available at: http://code.google.com/p/arc90labs-readability
     */
    
    var REGEXPS = {
        // NOTE: These two regular expressions are duplicated in
        // Readability.js. Please keep both copies in sync.
    unlikelyCandidates:
        /-ad-|ai2html|banner|breadcrumbs|combx|comment|community|cover-wrap|disqus|extra|footer|gdpr|header|legends|menu|related|remark|replies|rss|shoutbox|sidebar|skyscraper|social|sponsor|supplemental|ad-break|agegate|pagination|pager|popup|yom-remote/i,
        okMaybeItsACandidate: /and|article|body|column|content|main|shadow/i,
    };
    
    function isNodeVisible(node) {
        // Have to null-check node.style and node.className.includes to deal with SVG and MathML nodes.
        return (
                (!node.style || node.style.display != "none") &&
                !node.hasAttribute("hidden") &&
                //check for "fallback-image" so that wikimedia math images are displayed
                (!node.hasAttribute("aria-hidden") ||
                 node.getAttribute("aria-hidden") != "true" ||
                 (node.className &&
                  node.className.includes &&
                  node.className.includes("fallback-image")))
                );
    }
    
    /**
     * Decides whether or not the document is reader-able without parsing the whole thing.
     * @param {Object} options Configuration object.
     * @param {number} [options.minContentLength=140] The minimum node content length used to decide if the document is readerable.
     * @param {number} [options.minScore=20] The minumum cumulated 'score' used to determine if the document is readerable.
     * @param {Function} [options.visibilityChecker=isNodeVisible] The function used to determine if a node is visible.
     * @return {boolean} Whether or not we suspect Readability.parse() will suceeed at returning an article object.
     */
    function isProbablyReaderable(doc, options = {}) {
        // For backward compatibility reasons 'options' can either be a configuration object or the function used
        // to determine if a node is visible.
        if (typeof options == "function") {
            options = { visibilityChecker: options };
        }
        
        var defaultOptions = {
            minScore: 20,
            minContentLength: 140,
            visibilityChecker: isNodeVisible,
        };
        options = Object.assign(defaultOptions, options);
        
        var nodes = doc.querySelectorAll("p, pre, article");
        
        // Get <div> nodes which have <br> node(s) and append them into the `nodes` variable.
        // Some articles' DOM structures might look like
        // <div>
        //   Sentences<br>
        //   <br>
        //   Sentences<br>
        // </div>
        var brNodes = doc.querySelectorAll("div > br");
        if (brNodes.length) {
            var set = new Set(nodes);
            [].forEach.call(brNodes, function (node) {
                set.add(node.parentNode);
            });
            nodes = Array.from(set);
        }
        
        var score = 0;
        // This is a little cheeky, we use the accumulator 'score' to decide what to return from
        // this callback:
        return [].some.call(nodes, function (node) {
            if (!options.visibilityChecker(node)) {
                return false;
            }
            
            var matchString = node.className + " " + node.id;
            if (
                REGEXPS.unlikelyCandidates.test(matchString) &&
                !REGEXPS.okMaybeItsACandidate.test(matchString)
                ) {
                    return false;
                }
            
            if (node.matches("li p")) {
                return false;
            }
            
            var textContentLength = node.textContent.trim().length;
            if (textContentLength < options.minContentLength) {
                return false;
            }
            
            score += Math.sqrt(textContentLength - options.minContentLength);
            
            if (score > options.minScore) {
                return true;
            }
            return false;
        });
    }
    
    if (typeof module === "object") {
        /* eslint-disable-next-line no-redeclare */
        /* global module */
        module.exports = isProbablyReaderable;
    }
    
    // ==== Readability-readerable.js ここまで ====
    
    // ==== 紙面に出す言葉 ====
    //
    // 抜き出した本文に JS が書き足す言葉 (「前の話」「次の話」「商品のページへ」) は、端末の言語で選ぶ。
    // Swift の翻訳 (Localizable.xcstrings) は JS からは引けないので、ここに日本語と英語を並べて持つ。
    // 読めなかった理由は言葉ではなく種類 (errorCode) で返し、画面の文は Swift 側の翻訳で出す
    var JAPANESE = /^ja\b/i.test((navigator.languages && navigator.languages[0]) || navigator.language || "");

    function say(ja, en) {
        return JAPANESE ? ja : en;
    }

    // ==== 汎用の抜き出し（Readability） ====
    
    // ==== 抜き出す前の掃除 ====
    //
    // Readability は「comment」「sidebar」「related」などの名前の箱を本文の候補から外すが、
    // 「人気の記事」「おすすめ」「ニュースレター」のような箱は名前が載っていないので残ってしまう。
    // しかも中身を後から JS で入れる作りだと、見出しと空の箇条書きだけが紙面に残る
    // (Vogue の「Most Popular」= RecircMostPopularWrapper)。
    // 抜き出す前に、名前 (class / id) でそれと分かる箱を取り除く。
    // CSS-in-JS のサイトは「RecircMostPopularWrapper-kZskQo」のような名前なので、語の一部でも当てる。
    // 日経の「こちらもおすすめ」は relatedArticles_…、キーワードの札は keywordListContainer…、
    // 有料会員の勧誘は paywall_…。Readability も related は嫌うが、名前に article が入っていると見逃す
    // AP の本文に挟まる関連記事の札は PagePromo、広告の枠は「FreeStar Advertisement」「leaderboard」。
    // Al Jazeera の「Recommended Stories」は section.more-on、Guardian の関連記事の札は richLink
    // ITmedia の記事の下の「SpecialPR」は #BelowArtNative / #BelowArtLink、共有と「印刷する」は p-sns-side、
    // 右の欄は l-block__side (新しい作り) と colBox (前からの作り。ランキング・過去記事カレンダー)。
    // ねとらぼの Amazon の商品の札は embed-affiliate、「※アフィリエイト…」の一文と筆者紹介は author-info-txt / post-author、
    // 目次は mokuji、「Google で優先するソースとして追加」は google-preferred-source、求人は kyujin-widget / job-item、
    // Amazon のセールの宣伝 (画像・ボタン・「ねとらぼ読者に人気の商品はこちら！」) は cx_pp_events_…。
    // ITmedia の 2 ページ目の頭の「印刷する」「Google で優先する…」は p-article-info__link、
    // ねとらぼの本文に挟まる広告の枠 (「advertisement」の札) は contents_bannar (bannar は綴りのまま)。
    // familie.de・desired.de (同じ作り) の本文に挟まる「Lesenswert」(読む価値あり = おすすめ記事) は alice-oembed-reco。
    // reco は record・recover などの一部にもなるので、- _ 空白で区切られた一語のときだけ当てる
    var CLUTTER_NAMES = /(^|[-_\s])recos?([-_\s]|$)|recirc|related|most-?popular|popular-?(posts|articles|list|ranking)|ranking|recommend|you-?may-?also|also-?like|outbrain|taboola|newsletter|read-?more-?list|trending|keyword-?list|tag-?list|article-?tags|paywall|promo|advertisement|leaderboard|more-on|rich-?link|belowart|p-sns|sns-?share|social-?share|share-?(buttons|bar|tools)|l-block__side|colbox|mailmagazine|affiliate|post-author|author-info|mokuji|preferred-source|kyujin|job-item|cx_pp_events|article-info__link|bannar/i;

    // 名前 (class / id) ではなく、属性で見分ける箱
    var CLUTTER_SELECTORS = [
        '[data-spacefinder-role="richLink"]',      // Guardian の本文に挟まる関連記事の札
        'gu-island[name="RichLinkComponent"]'
    ].join(", ");

    // 関連記事の見出し。この見出しを頭に載せた「ほとんどリンクの箱」は、名前が何であれ関連記事の欄とみなす
    var RELATED_HEADINGS = /^(recommended( stories| for you| reading)?|related( stories| articles| content| coverage| news)?|more (on|from|stories|to read)( this story| this topic)?|read (more|next)|you (may|might) (also )?like|editor'?s picks|most (read|viewed|popular)|関連記事|関連ニュース|こちらもおすすめ|おすすめ記事|あわせて読みたい|合わせて読みたい|人気記事|よく読まれている記事|この記事を読んだ人におすすめ|.{0,20}人気の?(アイテム|商品)(top\s*\d+|ランキング)?|求人情報|lesenswert|auch interessant|das könnte (dich|sie) auch interessieren|mehr zum thema|weitere artikel|meistgelesen|(à |a )?lire aussi|sur le même sujet|les plus lus|à voir aussi|nos articles similaires)\s*[:：]?$/i;

    // 箱の中で、リンクの文字が占める割合
    function linkDensityOf(el) {
        var all = (el.textContent || "").replace(/\s+/g, "").length;
        if (!all) { return 0; }
        var linked = 0;
        [].forEach.call(el.querySelectorAll("a"), function (a) {
            linked += (a.textContent || "").replace(/\s+/g, "").length;
        });
        return linked / all;
    }

    // ==== 抜き出す前の下ごしらえ：サイトごとの本文の箱 ====
    //
    // 本文の短いページ (写真が主の 2 ページ目など) では、Readability が本文の箱ではなくページ全体を選び、
    // 右の欄 (ランキング・過去記事カレンダー・最新トピックス) やメールマガジンの勧誘まで本文に入れてしまう
    // (ITmedia の 2 ページ目)。本文の箱の場所が決まっているサイトは、抜き出す前に <body> をその箱だけにする。
    // 箱が見つからない・中身が空なら何もしない
    var ARTICLE_ROOTS = [
        // ITmedia。前からの作り (Mobile・エンタープライズなど) は #cmsBody、新しい作り (AI＋) は .l-block__main
        { host: /(^|\.)www\.itmedia\.co\.jp$/, selector: "#cmsBody, .l-block__main" },
        // ねとらぼ。2 ページ目以降は写真と埋め込みの投稿が主で、Readability が著作権の一行を本文に選んでしまった
        { host: /(^|\.)nlab\.itmedia\.co\.jp$/, selector: "#container" }
    ];

    // ==== 抜き出す前の下ごしらえ：記事が次々に継ぎ足されるページ ====
    //
    // 読み進めると次の記事を下に継ぎ足していくページ (AOL) では、一枚のページに記事がいくつも並ぶ。
    // Readability は一番文字の多い記事を選ぶので、読んでいた記事とは別の記事がリーダーに出た。
    // 見出し (h1) を一つずつ抱えた <article> が二つ以上並んでいたら、そのうち一つに絞る。
    //   1. 画面の真ん中にある記事 (今読んでいる記事)
    //   2. 無ければ、題 (<title>。継ぎ足す作りのページは読み進めると題も書き換える) と見出しが合う記事
    //   3. それも無ければ最初の記事
    // 絞ったら、その記事 (本物のページの要素) を覚えておく。冒頭の画像を探すときに、ほかの記事の写真を拾わないため
    var currentStory = null;

    function narrowToCurrentStory(copy) {
        currentStory = null;
        var stories = [];
        [].forEach.call(document.querySelectorAll("h1"), function (h1) {
            var story = h1.closest("article, [role='article']");
            if (story && stories.indexOf(story) < 0) { stories.push(story); }
        });
        if (stories.length < 2 || stories.length !== document.querySelectorAll("h1").length) { return null; }
        if (stories.some(function (a) { return stories.some(function (b) { return a !== b && a.contains(b); }); })) { return null; }

        var middle = (window.innerHeight || 0) / 2;
        var chosen = stories.filter(function (story) {
            var box = story.getBoundingClientRect();
            return box.height > 0 && box.top <= middle && box.bottom >= middle;
        })[0];
        if (!chosen) {
            var squash = function (t) { return (t || "").replace(/\s+/g, "").toLowerCase(); };
            var title = squash(document.title);
            chosen = stories.filter(function (story) {
                var heading = squash(story.querySelector("h1").textContent);
                return heading && title.indexOf(heading) >= 0;
            })[0] || stories[0];
        }

        // 複製の側の同じ記事 (どちらも同じ並びの <article> の何番目か) で、<body> を置き換える
        var selector = "article, [role='article']";
        var index = [].indexOf.call(document.querySelectorAll(selector), chosen);
        var twin = copy.querySelectorAll(selector)[index];
        if (!twin || !copy.body) { return null; }
        while (copy.body.firstChild) { copy.body.removeChild(copy.body.firstChild); }
        copy.body.appendChild(twin);
        currentStory = chosen;
        return { title: chosen.querySelector("h1").textContent.replace(/\s+/g, " ").trim() };
    }

    function narrowToArticle(doc, pageURL) {
        var host = "";
        try { host = new URL(pageURL).hostname; } catch (e) { return; }
        var rule = ARTICLE_ROOTS.filter(function (r) { return r.host.test(host); })[0];
        var body = doc.body;
        if (!rule || !body) { return; }
        var root = doc.querySelector(rule.selector);
        if (!root) { return; }
        var text = (root.textContent || "").replace(/\s+/g, "").length;
        if (text < 50 && !root.querySelector("img")) { return; }
        // 見出し (h1) が箱の外にあれば、題の手がかりとして一緒に残す
        var h1 = root.querySelector("h1") ? null : doc.querySelector("h1");
        while (body.firstChild) { body.removeChild(body.firstChild); }
        if (h1) { body.appendChild(h1); }
        body.appendChild(root);
    }

    function removeClutter(doc) {
        var body = doc.body;
        if (!body) { return; }
        // ページの文字数 (<script> の中の JSON などは数えない。Vogue は本文 6 千字に対して script が 30 万字あった)
        var total = (body.textContent || "").length;
        [].forEach.call(body.querySelectorAll("script, style, noscript, template"), function (el) {
            total -= (el.textContent || "").length;
        });
        total = Math.max(total, 1);
        var found = [].slice.call(body.querySelectorAll("[class], [id]")).filter(function (el) {
            var name = (typeof el.className === "string" ? el.className : "") + " " + (el.id || "");
            return CLUTTER_NAMES.test(name);
        });
        found.forEach(function (el) {
            if (!el.isConnected) { return; }
            // 本文を抱えていそうな箱は残す (名前の当て方が外れて、記事ごと消してしまわないように)。
            // 記事の見出し (h1) を含む、長い段落が三つ以上ある、ページの文字の四割を超える、のどれか。
            // (<article> を含むかは見ない。日経のおすすめ欄は記事の札が一枚ずつ <article> になっている)
            if (el.querySelector("h1")) { return; }
            var longParagraphs = [].filter.call(el.querySelectorAll("p"), function (p) {
                return (p.textContent || "").trim().length >= 60;
            }).length;
            if (longParagraphs >= 3) { return; }
            if ((el.textContent || "").length > total * 0.4) { return; }
            el.parentNode.removeChild(el);
        });

        [].slice.call(body.querySelectorAll(CLUTTER_SELECTORS)).forEach(function (el) {
            if (el.isConnected && !el.querySelector("h1")) { el.parentNode.removeChild(el); }
        });

        // 「Recommended Stories」「関連記事」のような見出しを頭に載せた、ほとんどリンクだけの箱を消す。
        // 見出しから外側へ 4 段まで上り、リンクの割合が半分以上で、h1 を含まず、文字が多すぎない一番外側の箱を選ぶ
        [].slice.call(body.querySelectorAll("h2, h3, h4, h5, h6, p, span, div, strong")).forEach(function (heading) {
            if (!heading.isConnected || heading.children.length > 1) { return; }
            var label = (heading.textContent || "").replace(/\s+/g, " ").trim();
            if (!label || label.length > 40 || !RELATED_HEADINGS.test(label)) { return; }
            var box = null;
            var node = heading.parentElement;
            for (var depth = 0; depth < 4 && node && node !== body; depth++) {
                if (/^(ARTICLE|MAIN)$/.test(node.tagName) || node.querySelector("h1")) { break; }
                var size = (node.textContent || "").length;
                if (size > 3000 || size > total * 0.4) { break; }
                if (node.querySelector("a") && linkDensityOf(node) >= 0.5) { box = node; }
                node = node.parentElement;
            }
            if (box) { box.parentNode.removeChild(box); return; }
            // 見出しと一覧が箱に包まれず、本文と同じ段に並んでいる作り (ねとらぼの「人気アイテムTOP3」の h3 + ul、
            // 「この記事を読んだ人におすすめ」の h2 + 記事の札が一枚ずつ)。
            // 見出しのすぐ後ろに「ほとんどリンクの一覧・札」が続く間、それを見出しと一緒に消す。
            // 後ろに何も無い見出し (一覧を JS が後から入れる・一覧の箱を上で消した。ITmedia の「関連記事」) は見出しだけ消す
            var next = heading.nextElementSibling;
            if (!next) {
                if (/^H[2-6]$/.test(heading.tagName)) { heading.parentNode.removeChild(heading); }
                return;
            }
            function isLinkList(el) {
                return el && /^(UL|OL|DIV)$/.test(el.tagName) && el.querySelector("a") && linkDensityOf(el) >= 0.5 &&
                    (el.textContent || "").length <= 3000 && !el.querySelector("h1");
            }
            if (!isLinkList(next)) { return; }
            while (isLinkList(next)) {
                var after = next.nextElementSibling;
                next.parentNode.removeChild(next);
                next = after;
            }
            heading.parentNode.removeChild(heading);
        });

        // 中身の入っていない箇条書き (後から JS で埋める一覧の抜け殻) も消す
        [].slice.call(body.querySelectorAll("ul, ol")).forEach(function (list) {
            if (!list.isConnected) { return; }
            var empty = !(list.textContent || "").trim() && !list.querySelector("img, picture, video, svg");
            if (empty) { list.parentNode.removeChild(list); }
        });
    }

    // ==== 抜き出す前の下ごしらえ：まだ組み上がっていないグラフを組む ====
    //
    // Guardian の本文のグラフ (Datawrapper) は、サーバーが返す HTML では <gu-island name="InteractiveBlockComponent">
    // という空の札で、ページの JS が後から <iframe> を中に作る。JS が動く前 (保存した HTML、読み込みの途中) でも
    // グラフが入るよう、札に書いてある URL (props の url) から <iframe> を作っておく
    function buildPendingEmbeds(doc) {
        [].slice.call(doc.querySelectorAll('gu-island[name="InteractiveBlockComponent"]')).forEach(function (island) {
            if (island.querySelector("iframe")) { return; }
            var url = "";
            try { url = JSON.parse(island.getAttribute("props") || "{}").url || ""; } catch (e) { return; }
            if (!/^https:\/\//.test(url)) { return; }
            var frame = doc.createElement("iframe");
            frame.setAttribute("src", url);
            frame.setAttribute("height", "450");
            island.appendChild(frame);
        });
    }

    // ==== 抜き出す前の下ごしらえ：写真を素直な <figure> に組み直す ====
    //
    // 写真は「div > div > picture > source×5 + img」に説明や「拡大」ボタン・クレジットのリンクが付いた
    // 入れ子になっていることが多い (CNN)。Readability はこの入れ子の div を「文字が少なくリンクが多い箱」と見て
    // 丸ごと捨てることがある (しかもページの JS がボタンを足した後の実物でだけ起きるので、保存した HTML では再現しない)。
    // Readability は <figure> 自体は捨てないので、抜き出す前に大きな写真を
    // <figure><img src alt><figcaption>説明</figcaption></figure> に組み直しておく。
    //
    // copy は Readability に渡す複製、live は本物のページ。複製の画像は読み込まれていないので、
    // 実際の大きさ (naturalWidth) や実際に読んだ URL (currentSrc) は、同じ順番の本物の画像から取る
    // 複製の画像と本物の画像を、同じ順番どうしで組にする (複製をいじる前に一度だけ作る)
    function pairImages(copy, live) {
        var pairs = new Map();
        var copies = [].slice.call(copy.querySelectorAll("img"));
        var lives = [].slice.call(live.querySelectorAll("img"));
        if (copies.length === lives.length) {
            copies.forEach(function (img, i) { pairs.set(img, lives[i]); });
        }
        return pairs;
    }

    // ==== 抜き出す前の下ごしらえ：遅延読み込みの画像 ====
    //
    // 画面に近づくまで本物の画像を読まない作りでは、src に透明な仮の絵 (data:image/svg+xml など) を入れ、
    // 本物の URL を data-lazy-src・data-src などに隠している (WordPress の WP Rocket。Wanderlust Storytellers)。
    // Readability は base64 でない仮の絵を本物とみなして残すので、紙面には透明な絵が並ぶだけになる。
    // 複製の画像で、src が仮の絵なら隠してある URL に差し替える (srcset と <picture> の <source> も)
    var LAZY_SRC_ATTRS = ["data-lazy-src", "data-src", "data-original", "data-lazy", "data-orig-src", "data-hi-res-src"];
    var LAZY_SRCSET_ATTRS = ["data-lazy-srcset", "data-srcset"];

    function isPlaceholderSource(src) {
        return !src || /^data:/i.test(src) ||
            /(^|\/)(blank|spacer|placeholder|transparent|pixel|lazy)[^\/]*\.(gif|png|svg)(\?|$)/i.test(src);
    }

    function hiddenSource(el, names) {
        for (var i = 0; i < names.length; i++) {
            var value = el.getAttribute(names[i]);
            if (value && !/^data:/i.test(value)) { return value; }
        }
        return "";
    }

    function resolveLazyImages(copy) {
        [].forEach.call(copy.querySelectorAll("img"), function (img) {
            if (isPlaceholderSource(img.getAttribute("src"))) {
                var src = hiddenSource(img, LAZY_SRC_ATTRS);
                if (src) { img.setAttribute("src", src); }
            }
            var srcset = img.getAttribute("srcset");
            if (!srcset || /^data:/i.test(srcset)) {
                var set = hiddenSource(img, LAZY_SRCSET_ATTRS);
                if (set) { img.setAttribute("srcset", set); }
            }
            var sizes = img.getAttribute("data-lazy-sizes");
            if (sizes && !img.getAttribute("sizes")) { img.setAttribute("sizes", sizes); }
        });
        [].forEach.call(copy.querySelectorAll("picture source"), function (source) {
            var srcset = source.getAttribute("srcset");
            if (!srcset || /^data:/i.test(srcset)) {
                var set = hiddenSource(source, LAZY_SRCSET_ATTRS);
                if (set) { source.setAttribute("srcset", set); }
            }
        });
    }

    function absoluteURL(url) {
        try { return new URL(url, document.baseURI).href; } catch (e) { return ""; }
    }

    // 画像の URL を一つ選ぶ。src → 本物が実際に読んだ URL → srcset の最初、の順
    function bestImageSource(img, real) {
        var src = img.getAttribute("src") || "";
        if (src && !/^data:/.test(src)) { return absoluteURL(src); }
        if (real && real.currentSrc && !/^data:/.test(real.currentSrc)) { return real.currentSrc; }
        var picture = img.closest("picture");
        var source = picture && picture.querySelector("source[srcset]");
        var set = parseSrcset(img.getAttribute("srcset") || img.getAttribute("data-srcset") ||
                              (source && source.getAttribute("srcset")) || "");
        if (set.length === 0) { return ""; }
        // 幅が書いてあれば、紙面に十分な大きさ (1280 まで) のうち一番大きい物。無ければ最初の物
        var sized = set.filter(function (item) { return item.width && item.width <= 1280; })
                       .sort(function (a, b) { return b.width - a.width; });
        return absoluteURL((sized[0] || set[0]).url);
    }

    function normalizeFigures(copy, pairs) {
        [].slice.call(copy.querySelectorAll("img")).forEach(function (img) {
            if (!img.isConnected || img.closest("figure, a, header, nav, footer")) { return; }
            var real = pairs.get(img) || {};
            var width = real.naturalWidth || parseInt(img.getAttribute("width") || "0", 10);
            // 小さい画像 (アイコン・顔写真・記事の札の小さな絵) は触らない
            if (width && width < 300) { return; }
            if (!width && !img.closest("picture")) { return; }
            var src = bestImageSource(img, real);
            if (!src) { return; }

            // 写真一枚分の入れ子 (= 中に画像が一枚だけで、長い文を含まない一番外側の箱) を探す
            var component = img.closest("picture") || img;
            for (var depth = 0; depth < 5; depth++) {
                var parent = component.parentElement;
                if (!parent || parent === copy.body || /^(ARTICLE|MAIN|SECTION|P|LI|TD)$/.test(parent.tagName)) { break; }
                if (parent.querySelectorAll("img").length !== 1) { break; }
                var long = [].some.call(parent.querySelectorAll("p"), function (p) {
                    return (p.textContent || "").trim().length >= 200;
                });
                if (long || (parent.textContent || "").trim().length > 400) { break; }
                component = parent;
            }
            // 文の途中に置かれた画像 (段落の中の画像) は組み直さない
            if (component.parentElement && component.parentElement.tagName === "P") { return; }

            var caption = "";
            var note = component === img ? null : component.querySelector("figcaption, [class*='caption'], [class*='Caption']");
            if (note) { caption = note.textContent.replace(/\s+/g, " ").trim(); }
            var credit = component === img ? null : component.querySelector("[class*='credit'], [class*='Credit']");
            if (credit && (!note || !note.contains(credit))) {
                var who = credit.textContent.replace(/\s+/g, " ").trim();
                if (who && caption.indexOf(who) < 0) { caption += (caption ? " " : "") + "(" + who + ")"; }
            }

            var figure = copy.createElement("figure");
            var clean = copy.createElement("img");
            clean.setAttribute("src", src);
            clean.setAttribute("alt", img.getAttribute("alt") || "");
            figure.appendChild(clean);
            if (caption) {
                var figcaption = copy.createElement("figcaption");
                figcaption.textContent = caption;
                figure.appendChild(figcaption);
            }
            component.parentNode.replaceChild(figure, component);
        });
    }

    // ==== 抜き出す前の下ごしらえ：商品の札を <figure> に組み直す ====
    //
    // 雑誌の記事に挟まる商品の札 (写真・ブランド・商品名・「￥31,900 MAISON MARGIELA」の購入ボタン)。
    // Readability は、写真のリンクが aria-hidden="true" (読み上げでは飛ばす飾り) だと「見えない」として捨て、
    // 購入ボタンは「リンクだけの箱」として捨てるので、ブランドと商品名の文字しか残らない (Vogue の UnifiedProductCard)。
    // 抜き出す前に <figure class="product"> (写真・文字・購入のリンク) に組み直しておく。
    // 札の見分け方は名前 (class) で。Condé Nast の雑誌 (Vogue・GQ・WIRED など) は「product-embed」「UnifiedProductCard」
    // Readability に渡す設定。class は既定で全部消されるので、紙面の CSS が当てる名前 (商品の札) だけ残させる。
    // linkDensityModifier はリンクの多い段落を少し大目に見る (GIGAZINE の冒頭段落が消えたため)
    // allowedVideoRegex は、Readability が捨てずに残す <iframe> の行き先。既定の動画サイト (YouTube など) に、
    // 報道でよく使うグラフのサービス (Datawrapper・Flourish・Infogram・Our World in Data、Guardian のグラフ) を足す
    var READABILITY_OPTIONS = {
        linkDensityModifier: 0.1,
        classesToPreserve: ["product", "buy"],
        allowedVideoRegex: /\/\/(www\.)?((dailymotion|youtube|youtube-nocookie|player\.vimeo|v\.qq|bilibili|live\.bilibili)\.com|(archive|upload\.wikimedia)\.org|player\.twitch\.tv|datawrapper\.dwcdn\.net|interactive\.guim\.co\.uk|flo\.uri\.sh|public\.flourish\.studio|e\.infogram\.com|ourworldindata\.org\/grapher)/i
    };

    var PRODUCT_CARD_NAMES = /product-?embed|product-?card|productcard/i;

    function normalizeProducts(copy, pairs) {
        var cards = [].slice.call(copy.querySelectorAll("[class]")).filter(function (el) {
            return typeof el.className === "string" && PRODUCT_CARD_NAMES.test(el.className);
        });
        // 入れ子になった札の部品は、一番外側の札にまとめる
        cards = cards.filter(function (el) {
            return !cards.some(function (other) { return other !== el && other.contains(el); });
        });
        cards.forEach(function (card) {
            // 本文を抱えていそうなら札ではない
            if ((card.textContent || "").trim().length > 400 || card.querySelectorAll("img").length > 2) { return; }
            var links = [].filter.call(card.querySelectorAll("a[href]"), function (a) {
                return /^https?:/i.test(absoluteURL(a.getAttribute("href")));
            });
            if (links.length === 0) { return; }
            // 購入ボタン = 文字のあるリンクの最後。無ければ最初のリンク
            var labelled = links.filter(function (a) { return (a.textContent || "").trim(); });
            var cta = labelled[labelled.length - 1] || null;
            var href = absoluteURL((cta || links[0]).getAttribute("href"));

            var img = card.querySelector("img");
            var src = img ? bestImageSource(img, pairs.get(img)) : "";

            // 札の文字 (ブランド・商品名など)。購入ボタンの中の文字は除く
            var lines = [];
            [].forEach.call(card.querySelectorAll("p, h1, h2, h3, h4, h5, h6"), function (el) {
                if (cta && cta.contains(el)) { return; }
                if (el.querySelector("p, h1, h2, h3, h4, h5, h6")) { return; }
                var text = (el.textContent || "").replace(/\s+/g, " ").trim();
                if (text && lines.indexOf(text) < 0) { lines.push(text); }
            });
            var label = cta ? (cta.textContent || "").replace(/\s+/g, " ").trim() : "";
            if (!src && lines.length === 0) { return; }

            var figure = copy.createElement("figure");
            figure.className = "product";
            if (src) {
                var picture = copy.createElement("a");
                picture.setAttribute("href", href);
                var image = copy.createElement("img");
                image.setAttribute("src", src);
                image.setAttribute("alt", lines.join(" "));
                picture.appendChild(image);
                figure.appendChild(picture);
            }
            var caption = copy.createElement("figcaption");
            lines.forEach(function (text, i) {
                var line = copy.createElement(i === 0 ? "strong" : "span");
                line.textContent = text;
                caption.appendChild(line);
            });
            var buy = copy.createElement("a");
            buy.className = "buy";
            buy.setAttribute("href", href);
            buy.textContent = label || say("商品のページへ", "View product");
            caption.appendChild(buy);
            figure.appendChild(caption);
            card.parentNode.replaceChild(figure, card);
        });
    }

    // ==== 抜き出した後の掃除：本文の終わりのリンク集 ====
    //
    // 本文の最後に、編集部が手で書いた「【関連記事】・〇〇」「▶【写真】〇〇」のようなリンクだけの行が
    // 並ぶことがある (日経・MSN の配信記事)。本文の終わりから遡って、リンクと飾りの記号・決まり文句しか無い
    // 行を取り除き、ふつうの文が出てきたところで止める。途中にあるリンクの行には触らない
    var LINK_LIST_WORDS = /【?\s*(関連記事|関連ニュース|関連リンク|あわせて読みたい|合わせて読みたい|こちらもおすすめ|おすすめ記事|写真|動画|画像|related( articles| stories)?|read more|see also|more from)\s*】?/gi;
    var LINK_LIST_MARKS = /[\s▶▷►▸・■□●○◆◇◎★☆※>＞»→⇒\-–—|｜:：【】\[\]［］()（）「」]/g;

    function trimTrailingLinks(html) {
        var doc = document.implementation.createHTMLDocument("");
        var root = doc.createElement("div");
        root.innerHTML = html;

        // 行 = 中に別の行を持たない塊。画像を持つ行は本文の一部として扱う
        function isLinkLine(el) {
            if (el.querySelector("img, picture, video, figure, iframe")) { return false; }
            var text = el.textContent || "";
            [].forEach.call(el.querySelectorAll("a"), function (a) { text = text.replace(a.textContent, ""); });
            text = text.replace(LINK_LIST_WORDS, "").replace(LINK_LIST_MARKS, "");
            return text === "";
        }
        var lines = [].slice.call(root.querySelectorAll("p, li, h2, h3, h4, h5, h6, dt, dd, blockquote, div"))
            .filter(function (el) { return !el.querySelector("p, li, h2, h3, h4, h5, h6, dt, dd, blockquote, div"); });
        for (var i = lines.length - 1; i >= 0; i--) {
            var line = lines[i];
            if (!(line.textContent || "").trim() && !line.querySelector("img, picture, video, iframe")) {
                line.parentNode.removeChild(line);
                continue;
            }
            if (!isLinkLine(line)) { break; }
            line.parentNode.removeChild(line);
        }
        // 中身が空になった箇条書きも片付ける
        [].slice.call(root.querySelectorAll("ul, ol")).forEach(function (list) {
            if (!(list.textContent || "").trim() && !list.querySelector("img, picture, video")) {
                list.parentNode.removeChild(list);
            }
        });
        return root.innerHTML;
    }

    // ==== 抜き出した後の掃除：冒頭の画像 ====
    //
    // 記事の頭の大きな写真 (リード画像) は、本文の箱の外 (見出しの上や動画の表紙) に置かれていて、
    // Readability が拾わないことがある (CNN は動画の表紙が記事の写真を兼ねている)。
    // ページの og:image が実際にページに大きく出ていて、本文にまだ入っていなければ、本文の頭に足す。
    // og:image だけを頼りにしないのは、ロゴや共有用の画像を足してしまわないため

    // URL から、拡張子込みのファイル名 (小文字) を取り出す
    function imageFileName(url) {
        try { return decodeURIComponent(new URL(url, document.baseURI).pathname.split("/").pop()).toLowerCase(); }
        catch (e) { return ""; }
    }

    // 冒頭の画像の候補 { src, alt, caption } を、本文の頭に <figure class="lead"> として足す
    function withLeadImage(html, title) {
        var meta = document.querySelector('meta[property="og:image"], meta[name="og:image"], meta[name="twitter:image"]');
        var ogURL = meta ? absoluteURL(meta.getAttribute("content") || "") : "";
        var file = imageFileName(ogURL);
        var lead = null;
        // 代表の画像が本文にもう入っているか。入っていれば、それを頭に足すことはしない。
        // ただし帰らずに、見出しのすぐ下の別の写真 (Yle の動画の表紙) は探す
        // (前はここで帰っていたので、代表の画像が本文の途中の写真である Yle で表紙を拾えなかった)
        var ogInBody = file.length >= 5 && html.toLowerCase().indexOf(file) >= 0;
        if (file.length >= 5 && !ogInBody) {
            var img = [].slice.call(document.querySelectorAll("img")).filter(function (el) {
                if (imageFileName(el.currentSrc || el.getAttribute("src") || "") !== file) { return false; }
                // サイトの頭・ナビ・足・横の欄の画像は除く。ただし記事の見出し (h1) を抱えた <header> は記事の頭なので除かない
                // (Vogue の France・Germany は、見出しと冒頭の写真を一つの <header> に入れている)
                // 記事が並ぶページで一つに絞ったなら、その記事の中の画像だけ (代表の画像は最初の記事の物のことがある)
                if (currentStory && !currentStory.contains(el)) { return false; }
                var outside = el.closest("header, nav, footer, aside");
                if (outside && !(outside.tagName === "HEADER" && outside.querySelector("h1"))) { return false; }
                return knownWidth(el) >= 400;
            })[0];
            if (img) { lead = leadFromImage(img); }
        }
        // og:image がページに出ていなければ、見出しのすぐ下の写真 (Yle は動画の表紙が記事の写真)。
        // ただし本文が写真で始まっているなら足さない (大きさ違いで URL の違う同じ写真を二重にしないため)
        if (!lead) {
            var body = new DOMParser().parseFromString(html, "text/html").body;
            var firstImage = body.querySelector("img");
            var firstParagraph = body.querySelector("p");
            var startsWithImage = firstImage && (!firstParagraph ||
                (firstImage.compareDocumentPosition(firstParagraph) & Node.DOCUMENT_POSITION_FOLLOWING));
            // 表紙がまだ無いときの代わり (代表の画像) は、それが本文に無いときだけ使う (二重にしないため)
            if (!startsWithImage) { lead = heroNearHeading(title, ogInBody ? "" : ogURL); }
        }
        if (!lead || !lead.src) { return html; }
        var heroFile = imageFileName(lead.src);
        if (heroFile.length >= 5 && html.toLowerCase().indexOf(heroFile) >= 0) { return html; }
        var figure = '<figure class="lead"><img src="' + escapeHTML(lead.src) + '" alt="' + escapeHTML(lead.alt || "") + '">';
        if (lead.caption) {
            figure += "<figcaption>" + escapeHTML(lead.caption) + "</figcaption>";
        }
        return figure + "</figure>" + html;
    }

    // 画像の幅。読み込んだ実物の幅 → width 属性 → srcset (と <picture> の <source>) に書いてある一番大きい幅、の順。
    // まだ読み込んでいない画像 (と、画面に描かない試験の jsdom) では実物の幅が 0 なので、書いてある幅で見る
    function knownWidth(img) {
        var width = img.naturalWidth || parseInt(img.getAttribute("width") || "0", 10);
        if (width) { return width; }
        var sets = [img.getAttribute("srcset")];
        var picture = img.closest("picture");
        if (picture) {
            [].forEach.call(picture.querySelectorAll("source[srcset]"), function (source) { sets.push(source.getAttribute("srcset")); });
        }
        sets.forEach(function (set) {
            parseSrcset(set).forEach(function (item) { if (item.width > width) { width = item.width; } });
        });
        return width;
    }

    // <img> の要素から、冒頭の画像の候補を作る (説明は、包んでいる <figure> の figcaption から)
    function leadFromImage(img) {
        var host = img.closest("figure");
        var caption = host && host.querySelector("figcaption");
        return {
            src: img.currentSrc || bestImageSource(img, null),
            alt: img.getAttribute("alt") || "",
            caption: caption ? caption.textContent.replace(/\s+/g, " ").trim() : ""
        };
    }

    // ==== 見出しのすぐ下：サブタイトルと冒頭の画像 ====
    //
    // 記事の頭 (<header> の中など) にある「見出し・サブタイトル (リード文)・冒頭の写真」は、本文の箱の外にあるので
    // Readability が拾わない (Yle)。見出し (h1) のすぐ後ろに並ぶ物を見て、
    //   ・30〜500 字の段落 (または standfirst / dek / subtitle などの名前の箱) → サブタイトル (紙面の見出しの下に出す)
    //   ・幅 400 以上の写真 → 冒頭の画像 (本文の頭に置く)
    // を拾う。本文にもう入っている物は拾わない

    // 記事の題に当たる h1 (無ければ最初の h1)
    function titleHeading(title) {
        var squash = function (t) { return (t || "").replace(/\s+/g, "").toLowerCase(); };
        var want = squash(title);
        var all = [].slice.call(document.querySelectorAll("h1"));
        return all.filter(function (h) {
            var got = squash(h.textContent);
            return got && want && (want.indexOf(got) >= 0 || got.indexOf(want) >= 0);
        })[0] || all[0] || null;
    }

    // 見出しの後ろに並ぶ要素。h1 の弟たちと、h1 の親の弟たち (見出しが箱に包まれている作り) を 2 段まで
    function afterHeading(h1) {
        var found = [];
        var node = h1;
        for (var depth = 0; depth < 2 && node; depth++) {
            var next = node.nextElementSibling;
            for (var count = 0; next && count < 6; count++) {
                found.push(next);
                next = next.nextElementSibling;
            }
            node = node.parentElement;
            if (!node || /^(ARTICLE|MAIN|BODY)$/.test(node.tagName)) { break; }
        }
        return found;
    }

    var DEK_NAMES = /standfirst|dek|sub-?title|subhead|summary|lede|lead|description|excerpt|teaser|intro/i;

    function findDek(title, contentHTML) {
        var h1 = titleHeading(title);
        if (!h1) { return ""; }
        var squash = function (t) { return (t || "").replace(/\s+/g, ""); };
        var content = squash(new DOMParser().parseFromString(contentHTML, "text/html").body.textContent);
        var candidates = afterHeading(h1);
        for (var i = 0; i < candidates.length; i++) {
            var el = candidates[i];
            var name = (typeof el.className === "string" ? el.className : "") + " " + (el.id || "");
            if (el.tagName !== "P" && !DEK_NAMES.test(name)) { continue; }
            var text = (el.textContent || "").replace(/\s+/g, " ").trim();
            if (text.length < 30 || text.length > 500) { continue; }
            if (linkDensityOf(el) > 0.3) { continue; }
            // 本文の頭にもう入っているなら、二重にしない
            if (content.indexOf(squash(text).slice(0, 40)) >= 0) { return ""; }
            return text;
        }
        return "";
    }

    // 見出しのすぐ後ろの、幅 400 以上の写真。冒頭の画像の候補 { src, alt, caption } を返す。
    // 見出しのすぐ後ろに <figure> があるのに中に写真がまだ無い (動画のプレーヤーなどを JS が後から組む。Yle) ときは、
    // 記事の代表の画像 (og:image) で代える。説明はその <figure> の figcaption から
    function heroNearHeading(title, ogURL) {
        var h1 = titleHeading(title);
        if (!h1) { return null; }
        var candidates = afterHeading(h1);
        for (var i = 0; i < candidates.length; i++) {
            var el = candidates[i];
            var img = el.tagName === "IMG" ? el : el.querySelector("img");
            if (img && !img.closest("a")) {
                var width = img.naturalWidth || parseInt(img.getAttribute("width") || "0", 10);
                if (!width) {
                    // srcset の幅 (480w, 960w…) のうち一番大きい物
                    parseSrcset(img.getAttribute("srcset")).forEach(function (item) {
                        if (item.width > width) { width = item.width; }
                    });
                }
                if (width >= 400) { return leadFromImage(img); }
            }
            // 動画の表紙を <video poster> で持っている作り (写真の <img> が無い)
            var video = el.tagName === "VIDEO" ? el : el.querySelector("video[poster]");
            var poster = video && video.getAttribute("poster");
            if (!img && poster && !/^data:/.test(poster)) {
                var note = el.querySelector("figcaption");
                return { src: absoluteURL(poster), alt: "", caption: note ? note.textContent.replace(/\s+/g, " ").trim() : "" };
            }
            if (el.tagName === "FIGURE" && !img && ogURL) {
                var caption = el.querySelector("figcaption");
                return { src: ogURL, alt: "", caption: caption ? caption.textContent.replace(/\s+/g, " ").trim() : "" };
            }
        }
        return null;
    }

    // srcset を [{ url, width }] にする。
    // 区切りは「カンマ + 空白」か「カンマの直後に次の URL (https:// や /) が始まる所」。
    // URL の中にカンマを含む画像の配信元がある (Yle の「…/ar_16:9,w_480,default_yle-areena/…」) ので、
    // カンマだけでは切らない
    function parseSrcset(srcset) {
        return (srcset || "").split(/,\s+|,(?=https?:\/\/|\/)/).map(function (part) {
            var pieces = part.trim().split(/\s+/);
            var descriptor = pieces[1] || "";
            return { url: pieces[0] || "", width: /w$/.test(descriptor) ? parseInt(descriptor, 10) : 0 };
        }).filter(function (item) { return item.url; });
    }

    // 記事として読めそうか。Readability の判定は「140 字以上の段落」を数える英語向けの物差しで、
    // 一字に中身の詰まった日本語では足りない (ITmedia は段落を短く切るので、1 段落しか数えられず「読めない」になった)。
    // 日本語・中国語・韓国語のページは 60 字以上の段落を数える。一覧のページ (ITmedia・Yahoo!ニュースのトップや
    // カテゴリ) は 60 字にしても目安 (20) に届かないことを確かめた
    function looksReadable(doc) {
        if (isProbablyReaderable(doc)) { return true; }
        var lang = (doc.documentElement.getAttribute("lang") || "").toLowerCase();
        var cjk = /^(ja|zh|ko)/.test(lang) || /[\u3040-\u30ff\u4e00-\u9fff\uac00-\ud7af]/.test(doc.title || "");
        if (cjk && isProbablyReaderable(doc, { minContentLength: 60 })) { return true; }
        return readableWithLists(doc, cjk ? 60 : 140);
    }

    // Readability の判定は <p> と <pre> しか数えないので、本文の大半が箇条書きのページを取りこぼす
    // (Esquire.de のレシピ：前置きの段落が一つと、作り方の手順が <li>)。
    // 段落・箇条書き・引用のうち、中に別の段落を抱えない一番内側の物を、同じ物差し (長さ − 基準の平方根の和が 20 超) で数え直す。
    // 一覧のページを読めることにしないよう、リンクの多い物 (記事の札・目次) と、
    // ヘッダー・ナビ・フッター・横の欄・隠れた所の物は数えない
    function readableWithLists(doc, minLength) {
        var score = 0;
        [].forEach.call(doc.querySelectorAll("p, pre, li, blockquote"), function (node) {
            if (node.querySelector("p, pre, li, blockquote")) { return; }
            if (node.closest("nav, header, footer, aside, form, [hidden], [aria-hidden='true']")) { return; }
            var length = (node.textContent || "").replace(/\s+/g, " ").trim().length;
            if (length < minLength || linkDensityOf(node) > 0.3) { return; }
            score += Math.sqrt(length - minLength);
        });
        return score > 20;
    }

    // ==== 題からサイト名を剥がす ====
    //
    // Readability は題 (<title>) が「記事名 | サイト名」の形なら前の部分だけを取るが、取った部分が 4 単語以下だと
    // 「短すぎる」と見て、元の題全体に戻してしまう。単語は空白で数えるので、空白の無い日本語の題は丸ごと 1 単語になり、
    // いつも「| サイト名」が付いたまま残った (ケンのブログ「…作っています。 | inugaminé Blog」)。
    // 区切りで切った端の一切れがサイト名 (og:site_name など) と同じか、残りがページの見出し (h1) と同じなら、その端を剥がす。
    // サイト名が分からないページでは、剥がした一切れをサイト名に回す (紙面の見出しの上に金の字で出る)
    var TITLE_SEPARATOR = /(\s+[|\-–—»·]\s+|\s*｜\s*)/;

    function cleanTitle(title, siteName) {
        // split に括弧付きの正規表現を渡すと、区切りも残る: [文, 区切り, 文, 区切り, 文…]
        var pieces = (title || "").split(TITLE_SEPARATOR);
        if (pieces.length < 3) { return { title: title, siteName: siteName }; }
        var squash = function (t) { return (t || "").replace(/\s+/g, "").toLowerCase(); };
        var join = function (from, to) { return pieces.slice(from, to).join("").trim(); };
        var site = squash(siteName);
        var headings = [].slice.call(document.querySelectorAll("h1"))
            .map(function (h) { return squash(h.textContent); })
            .filter(function (t) { return t; });
        var last = pieces.length - 1;
        // 後ろの一切れを剥がす (「記事 | サイト」) か、前の一切れを剥がす (「サイト | 記事」)
        var tries = [
            { rest: join(0, last - 1), cut: pieces[last].trim() },
            { rest: join(2, pieces.length), cut: pieces[0].trim() }
        ];
        for (var i = 0; i < tries.length; i++) {
            var t = tries[i];
            if (!t.rest || !t.cut) { continue; }
            var isSite = site && squash(t.cut) === site;
            var isHeading = headings.indexOf(squash(t.rest)) >= 0;
            if (isSite || isHeading) {
                return { title: t.rest, siteName: siteName || (t.cut.length <= 40 ? t.cut : "") };
            }
        }
        return { title: title, siteName: siteName };
    }

    function extractGeneric() {
        // 記事っぽくないページは、抽出する前に除外する
        if (!looksReadable(document)) {
            return { url: document.URL, title: document.title, error: "記事ではなさそうです", errorCode: "notArticle" };
        }
        
        var article = null;
        try {
            // ページ本体ではなく、複製した DOM に対して実行する
            var copy = document.cloneNode(true);
            var pairs = pairImages(copy, document);
            resolveLazyImages(copy);
            normalizeProducts(copy, pairs);
            normalizeFigures(copy, pairs);
            buildPendingEmbeds(copy);
            narrowToArticle(copy, document.URL);
            var story = narrowToCurrentStory(copy);
            removeClutter(copy);
            article = new Readability(copy, READABILITY_OPTIONS).parse();
        } catch (e) {
            return { url: document.URL, title: document.title, error: String(e) };
        }
        
        if (!article) {
            return { url: document.URL, title: document.title, error: "本文が見つかりませんでした", errorCode: "noContent" };
        }
        
        var named = cleanTitle(article.title || document.title, article.siteName || "");
        // 記事が並ぶページで一つに絞ったなら、題はその記事の見出し (ページの題は最初の記事の物のことがある)
        if (story && story.title) { named.title = story.title; }
        return {
            url: document.URL,
            title: named.title,
            byline: article.byline || "",
            siteName: named.siteName || "",
            lang: article.lang || "",
            excerpt: article.excerpt || "",
            length: article.length || 0,
            dek: findDek(named.title, article.content || ""),
            content: withLeadImage(trimTrailingLinks(article.content || ""), named.title)
        };
    }
    
    // ==== 複数ページの記事をつなげる ====
    //
    // 「1 2 3 次へ」のように URL ごとに分かれた記事を、次のページを裏で取りに行って一枚につなげる。
    // 「次のページ」かどうかは、リンクの文字ではなく URL の形で決める (文字で決めると「次の記事」まで拾うため)。
    //   ・クエリ      … ?page=2 / ?p=2 など
    //   ・パスの末尾  … /記事/2/  /page/2/  /記事_2.html  /記事-2.html
    // 今のページの URL を「1ページ目」(または N ページ目) と読み、同じ形でページ番号だけが 1 進んだリンクを探す。
    // 念のため、取ってきたページの題 (<title>) が今のページと似ていなければ別の記事とみなして止める。

    var JOIN_MAX_PAGES = 20;     // つなげるのは最大でこのページ数まで
    var JOIN_TIME_BUDGET = 15000; // 続きのページを取りに行くのは、合わせてこの時間まで (ミリ秒)
    // ページ番号とみなす数の上限。/archives/123 → /archives/124 のような「記事の番号が一つ違い」を
    // ページ送りと取り違えないよう、大きな数はページ番号とみなさない
    var JOIN_PAGE_LIMIT = 50;
    var PAGE_PARAMS = ["page", "p", "pg", "pn", "pageno", "paged", "pnum"];

    // URL を「どの形で何ページ目か」の読み方の一覧にする。{ key, params, page, self }
    //   key    … 形の名前と、ページ番号を除いた場所 (同じ key なら同じ記事のページの候補)
    //   params … ページ番号以外のクエリ (並べ替え済みの「名前=値」の一覧)
    //   self   … true なら「この URL そのものを 1 ページ目とみなす」読み方
    function pageReadings(href, baseURI) {
        var url;
        try { url = new URL(href, baseURI); } catch (e) { return []; }
        if (!/^https?:$/.test(url.protocol)) { return []; }
        url.hash = "";
        var readings = [];
        var origin = url.origin;
        var path = url.pathname.replace(/\/+$/, "") || "/";

        function queryPairs(params) {
            var pairs = [];
            params.forEach(function (value, name) { pairs.push(name + "=" + value); });
            return pairs.sort();
        }

        // クエリのページ番号
        PAGE_PARAMS.forEach(function (name) {
            var params = new URLSearchParams(url.search);
            var value = params.get(name);
            params.delete(name);
            var key = "q:" + name + ":" + origin + path;
            if (value === null) {
                readings.push({ key: key, params: queryPairs(params), page: 1, self: true });
            } else if (/^\d{1,2}$/.test(value) && parseInt(value, 10) <= JOIN_PAGE_LIMIT) {
                readings.push({ key: key, params: queryPairs(params), page: parseInt(value, 10), self: false });
            }
        });

        // パスの末尾のページ番号
        var all = queryPairs(new URLSearchParams(url.search));
        var patterns = [
            { name: "page", re: /^(.*)\/page\/(\d{1,3})$/, base: function (m) { return m[1]; } },
            { name: "dir",  re: /^(.*)\/(\d{1,3})$/,       base: function (m) { return m[1]; } },
            { name: "file", re: /^(.*)[_-](\d{1,3})(\.[a-z]+)$/i, base: function (m) { return m[1] + m[3]; } }
        ];
        patterns.forEach(function (pattern) {
            readings.push({ key: "p:" + pattern.name + ":" + origin + path, params: all, page: 1, self: true });
            var m = path.match(pattern.re);
            if (m && parseInt(m[2], 10) <= JOIN_PAGE_LIMIT) {
                readings.push({ key: "p:" + pattern.name + ":" + origin + pattern.base(m), params: all,
                                page: parseInt(m[2], 10), self: false });
            }
        });
        return readings;
    }

    // 二つの読み方が同じ記事を指しているか。場所が同じで、残りのクエリの片方がもう片方に含まれていればよい
    // (東洋経済の「?display=b」のように、1 ページ目にだけ付く飾りのクエリがあるため)
    function sameArticle(a, b) {
        if (a.key !== b.key) { return false; }
        function within(small, large) {
            return small.every(function (pair) { return large.indexOf(pair) >= 0; });
        }
        return within(a.params, b.params) || within(b.params, a.params);
    }

    // URL から # 以降を落とした形
    function withoutHash(href, baseURI) {
        try { var url = new URL(href, baseURI); url.hash = ""; return url.href; } catch (e) { return null; }
    }

    // doc (URL は pageURL) の中から「次のページ」へのリンクを探す。
    // 見つかれば { url, reading, page } を、無ければ null を返す。
    // known (前に見つけた次のページの読み方の一覧) を渡すと、それと同じ記事を指す読み方だけに絞る
    function findNextPage(doc, pageURL, known) {
        var current = pageReadings(pageURL, pageURL).filter(function (r) {
            return !known || known.some(function (k) { return sameArticle(k, r); });
        });
        if (current.length === 0) { return null; }
        var here = withoutHash(pageURL, pageURL);
        var links = [].slice.call(doc.querySelectorAll("a[href], link[rel~='next'][href]"));
        for (var i = 0; i < links.length; i++) {
            var href = withoutHash(links[i].getAttribute("href"), doc.baseURI || pageURL);
            if (!href || href === here) { continue; }
            var readings = pageReadings(href, pageURL);
            for (var j = 0; j < readings.length; j++) {
                var r = readings[j];
                if (r.self || r.page < 2) { continue; }
                for (var k = 0; k < current.length; k++) {
                    if (current[k].page + 1 === r.page && sameArticle(current[k], r)) {
                        return { url: href, reading: r, page: r.page };
                    }
                }
            }
        }
        return null;
    }

    // 二つの題が同じ記事のものに見えるか。「題 (2/3) - サイト名」のような違いは許す
    function similarTitles(a, b) {
        a = (a || "").replace(/\s+/g, "");
        b = (b || "").replace(/\s+/g, "");
        if (!a || !b) { return true; }
        if (a === b || a.indexOf(b) >= 0 || b.indexOf(a) >= 0) { return true; }
        var n = 0;
        while (n < a.length && n < b.length && a[n] === b[n]) { n++; }
        return n >= Math.min(a.length, b.length) * 0.5;
    }

    // 取ってきたバイト列を文字にする。文字コードは応答の見出し、無ければ <meta charset> から
    function decodeHTML(buffer, contentType) {
        var charset = (/charset=["']?([\w-]+)/i.exec(contentType || "") || [])[1];
        if (!charset) {
            var head = new TextDecoder("latin1").decode(buffer.slice(0, 4096));
            charset = (/<meta[^>]+charset=["']?([\w-]+)/i.exec(head) || [])[1];
        }
        try {
            return new TextDecoder(charset || "utf-8").decode(buffer);
        } catch (e) {
            return new TextDecoder("utf-8").decode(buffer);
        }
    }

    // 続きのページを取ってきて、DOM にする (相対リンクが元のページ基準で解けるよう <base> を入れる)
    function fetchDocument(url) {
        return fetch(url, { credentials: "same-origin" })
        .then(function (response) {
            if (!response.ok) { throw new Error("HTTP " + response.status); }
            var type = response.headers.get("content-type") || "";
            return response.arrayBuffer().then(function (buffer) { return decodeHTML(buffer, type); });
        })
        .then(function (html) {
            var doc = new DOMParser().parseFromString(html, "text/html");
            if (!doc.querySelector("base[href]")) {
                var base = doc.createElement("base");
                base.setAttribute("href", url);
                (doc.head || doc.documentElement).insertBefore(base, (doc.head || doc.documentElement).firstChild);
            }
            return doc;
        });
    }

    // 本文の HTML から、ページ送り (「1 2 3 次へ」「続きを読む」など) を取り除く。
    // 同じ記事のページ (known と同じ記事を指す URL) へのリンクを消し、まわりにページ送りの文字しか残らない箱ごと消す
    function removePagination(html, known, pageURL) {
        var doc = document.implementation.createHTMLDocument("");
        var base = doc.createElement("base");
        base.setAttribute("href", pageURL);
        doc.head.appendChild(base);
        var root = doc.createElement("div");
        root.innerHTML = html;
        doc.body.appendChild(root);

        var anchors = [].slice.call(root.querySelectorAll("a[href]")).filter(function (a) {
            return pageReadings(a.getAttribute("href"), pageURL).some(function (r) {
                return known.some(function (k) { return sameArticle(k, r); });
            });
        });
        if (anchors.length === 0) { return html; }
        anchors.forEach(function (a) { a.setAttribute("data-mezzanine-pager", ""); });

        // 箱の中から、ページ送りのリンクの文字とページ送りらしい言葉を除いて、何も残らないか
        function onlyPagination(el) {
            var text = "";
            var walker = doc.createTreeWalker(el, NodeFilter.SHOW_TEXT);
            while (walker.nextNode()) {
                if (!walker.currentNode.parentNode.closest("[data-mezzanine-pager]")) {
                    text += walker.currentNode.nodeValue;
                }
            }
            text = text.replace(/次の?ページ|前の?ページ|次へ|前へ|続きを読む|続き|ページ|頁|最初|最後|next|prev(ious)?|page|first|last/gi, "");
            return !/[^\s\d\/|｜・…<>＜＞«»‹›←→〈〉《》()（）\[\]［］.,、。:：\-ー〜~]/.test(text);
        }

        anchors.forEach(function (a) {
            if (!a.isConnected) { return; }
            // 「?page=2#見出し」のような目次のリンクは、つなげた後は同じ紙面の中の見出しを指す。
            // 文字は残して、リンクだけ外す
            if (/#./.test(a.getAttribute("href"))) {
                while (a.firstChild) { a.parentNode.insertBefore(a.firstChild, a); }
                a.parentNode.removeChild(a);
                return;
            }
            var node = a;
            while (node.parentNode && node.parentNode !== root && onlyPagination(node.parentNode)) {
                node = node.parentNode;
            }
            node.parentNode.removeChild(node);
        });
        return root.innerHTML;
    }

    // first (汎用の抜き出しの結果) に、続きのページをつなげてから completion に渡す
    function joinPages(first, completion) {
        var next = findNextPage(document, document.URL, null);
        if (!next) { completion(first); return; }

        var started = Date.now();
        var known = [next.reading];
        var firstTitle = document.title;
        var visited = [withoutHash(document.URL, document.URL)];
        var texts = [];
        var parts = [{ page: next.page - 1, url: document.URL, content: first.content }];
        var length = first.length || 0;

        function finish() {
            if (parts.length < 2) { completion(first); return; }
            var html = parts.map(function (part, i) {
                var body = removePagination(part.content, known, part.url);
                var divider = i === 0 ? "" : '<div class="pagebreak" aria-hidden="true">' + part.page + "</div>";
                return divider + body;
            }).join("");
            var result = {};
            Object.keys(first).forEach(function (name) { result[name] = first[name]; });
            result.content = html;
            result.length = length;
            completion(result);
        }

        function step(target) {
            if (!target || parts.length >= JOIN_MAX_PAGES || Date.now() - started > JOIN_TIME_BUDGET ||
                visited.indexOf(target.url) >= 0) {
                finish();
                return;
            }
            visited.push(target.url);
            fetchDocument(target.url).then(function (doc) {
                if (!similarTitles(firstTitle, doc.title)) { finish(); return; }
                // 次のページは Readability より先に探す (Readability は渡した DOM を組み替え、ページ送りを捨ててしまう)
                var following = findNextPage(doc, target.url, known);
                // 取ってきたページは画面に出ていないので、画像の実際の大きさは分からない (属性の幅だけで判断する)
                var none = new Map();
                normalizeProducts(doc, none);
                normalizeFigures(doc, none);
                buildPendingEmbeds(doc);
                narrowToArticle(doc, target.url);
                removeClutter(doc);
                var article = new Readability(doc, READABILITY_OPTIONS).parse();
                var text = article && (article.textContent || "").replace(/\s+/g, "");
                // 中身が無い・前のページと同じ (存在しないページ番号で 1 ページ目が返ってくるサイトなど) なら止める
                if (!text || text.length < 100 || texts.indexOf(text) >= 0) { finish(); return; }
                texts.push(text);
                parts.push({ page: target.page, url: target.url, content: trimTrailingLinks(article.content || "") });
                length += article.length || 0;
                if (following) { known.push(following.reading); }
                step(following);
            }).catch(function () {
                finish();
            });
        }
        step(next);
    }

    // 汎用の抜き出しに、続きのページをつなげて completion に渡す。つなげる途中で何か起きても、1ページ目だけは必ず渡す
    function extractGenericJoined(completion) {
        waitForHeadingFigure(function () { extractGenericNow(completion); });
    }

    // 見出しのすぐ下の <figure> が、まだ空 (写真が無い) なら、写真が入るまで少しだけ (3 秒まで) 待つ。
    // Yle は冒頭の写真 (動画の表紙) を、ページを開いてから数秒後に JS で入れるので、
    // 早めに「読む」を押すと拾えなかった。そういう作りでないページは待たない
    function waitForHeadingFigure(proceed) {
        var h1 = document.querySelector("h1");
        var ready = function (figure) { return figure.querySelector("img, video[poster]"); };
        var pending = h1 && afterHeading(h1).filter(function (el) {
            return el.tagName === "FIGURE" && !ready(el);
        })[0];
        if (!pending) { proceed(); return; }
        var waited = 0;
        var timer = setInterval(function () {
            waited += 250;
            if (ready(pending) || waited >= 3000) {
                clearInterval(timer);
                proceed();
            }
        }, 250);
    }

    function extractGenericNow(completion) {
        var first = extractGeneric();
        if (first.error) { completion(first); return; }
        try {
            joinPages(first, completion);
        } catch (e) {
            completion(first);
        }
    }

    // ==== pixiv 小説専用の抜き出し ====
    
    // pixiv の小説ページなら作品 ID を、違うなら null を返す
    function pixivNovelId() {
        if (!/(^|\.)pixiv\.net$/.test(location.hostname)) return null;
        if (location.pathname !== "/novel/show.php") return null;
        return new URLSearchParams(location.search).get("id");
    }
    
    function escapeHTML(text) {
        return text
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;");
    }
    
    // 挿絵を1枚の図にする。画像の場所が分からない挿絵は消す
    function illustHTML(url) {
        if (!url) return "";
        return '<figure class="illust"><img src="' + escapeHTML(url) + '" alt="" loading="lazy"></figure>';
    }
    
    // pixiv 独自の記法で書かれた1ページ分の本文を、HTML にする。
    // images は挿絵の場所の表 { uploaded: { 画像ID: URL }, pixiv: { "作品ID" か "作品ID-ページ": URL } }
    function pixivPageToHTML(text, images) {
        return escapeHTML(text)
        // [[rb:漢字 > かんじ]] → ルビ（エスケープ後なので、> は &gt; になっている）
        .replace(/\[\[rb:\s*(.+?)\s*&gt;\s*(.+?)\s*\]\]/g, "<ruby>$1<rt>$2</rt></ruby>")
        // [[emphasismark:文字 > 印]] → 傍点（印の種類は気にせず、ゴマの点で打つ）
        .replace(/\[\[emphasismark:\s*(.+?)\s*&gt;\s*(.+?)\s*\]\]/g, '<em class="emphasis">$1</em>')
        // [b:太字] [i:斜体]
        .replace(/\[b:(.+?)\]/g, "<b>$1</b>")
        .replace(/\[i:(.+?)\]/g, "<i>$1</i>")
        // [chapter:見出し] → 見出し
        .replace(/\[chapter:\s*(.+?)\s*\]/g, "<h2>$1</h2>")
        // [[jumpuri:文字 > URL]] → リンク（http と https だけ）
        .replace(/\[\[jumpuri:\s*(.+?)\s*&gt;\s*(https?:\/\/[^\s\]]+)\s*\]\]/g, '<a href="$2">$1</a>')
        // 挿絵。[uploadedimage:画像ID] は小説に上げた画像、[pixivimage:作品ID(-ページ)] はイラスト作品
        .replace(/\[uploadedimage:(\d+)\]/g, function (_, id) { return illustHTML(images.uploaded[id]); })
        .replace(/\[pixivimage:([\d-]+)\]/g, function (_, key) { return illustHTML(images.pixiv[key]); })
        // ページ内ジャンプは、ひとまず消しておく
        .replace(/\[jump:[^\]]*\]/g, "");
    }
    
    // 挿絵の場所の表を作る。
    // 小説に上げた画像は本文データ (textEmbeddedImages) に入っている。
    // イラスト作品の挿絵は、pixiv の画面と同じく /ajax/novel/{id}/insert_illusts に問い合わせる
    function pixivImages(id, novel) {
        var images = { uploaded: {}, pixiv: {} };
        var embedded = novel.textEmbeddedImages || {};
        Object.keys(embedded).forEach(function (key) {
            var urls = embedded[key].urls || {};
            images.uploaded[key] = urls["1200x1200"] || urls["480mw"] || urls.original || "";
        });
        
        var keys = [];
        novel.content.replace(/\[pixivimage:([\d-]+)\]/g, function (_, key) {
            if (keys.indexOf(key) < 0) keys.push(key);
            return "";
        });
        if (keys.length === 0) return Promise.resolve(images);
        
        var query = keys.map(function (key) { return "id%5B%5D=" + encodeURIComponent(key); }).join("&");
        return fetch("/ajax/novel/" + encodeURIComponent(id) + "/insert_illusts?" + query, { credentials: "same-origin" })
        .then(function (response) { return response.json(); })
        .then(function (json) {
            var body = (json && !json.error && json.body) || {};
            keys.forEach(function (key) {
                var entry = body[key];
                var urls = entry && entry.visible && entry.illust && entry.illust.images;
                if (urls) images.pixiv[key] = urls.medium || urls.original || "";
            });
            return images;
        })
        // 問い合わせに失敗しても本文は読めるように、挿絵だけ諦める
        .catch(function () { return images; });
    }
    
    // シリーズの前の話・次の話へのリンク
    function seriesNavHTML(nav) {
        if (!nav) return "";
        
        function link(item, label, className) {
            // 前（次）の話が無いときは、空の箱で場所だけ取っておく
            if (!item || !item.available) return '<span class="' + className + '"></span>';
            var url = "https://www.pixiv.net/novel/show.php?id=" + encodeURIComponent(item.id);
            // 内側の .face は、六角形の縁を描くための二枚重ねの内側 (ReaderTemplate の CSS)
            return '<a class="' + className + '" href="' + url + '"><span class="face">' +
            "<small>" + label + "</small>" + escapeHTML(item.title) + "</span></a>";
        }
        
        return '<nav class="series">' +
        '<p class="series-title">' + escapeHTML(nav.title) + "</p>" +
        '<div class="series-links">' +
        link(nav.prev, say("← 前の話", "← Previous"), "prev") +
        link(nav.next, say("次の話 →", "Next →"), "next") +
        "</div></nav>";
    }
    
    function extractPixivNovel(id, completion) {
        fetch("/ajax/novel/" + encodeURIComponent(id), { credentials: "same-origin" })
        .then(function (response) { return response.json(); })
        .then(function (json) {
            if (json.error || !json.body || !json.body.content) {
                throw new Error(json.message || "本文データがありません");
            }
            var novel = json.body;
            return pixivImages(id, novel).then(function (images) {
                var pages = novel.content.split("[newpage]");
                
                var html = pages.map(function (page, i) {
                    // 2ページ目以降の頭に、ページ番号入りの区切りを置く
                    var divider = i === 0 ? "" : '<div class="pagebreak" aria-hidden="true">' + (i + 1) + "</div>";
                    // 前後の改行だけ削る（trim() だと行頭の全角スペースまで消えてしまう）
                    var body = page.replace(/^\n+|\n+$/g, "");
                    return divider + '<div class="novel-page">' + pixivPageToHTML(body, images) + "</div>";
                }).join("");
                
                html += seriesNavHTML(novel.seriesNavData);
                // 作者が勧める表示の向き (suggestedSettings.viewMode)。
                // pixiv の画面の決まりでは 0 = 既定 (横書き)、1 = 縦書き、2 = 横書き
                var settings = novel.suggestedSettings || {};
                completion({
                    url: document.URL,
                    title: novel.title || document.title,
                    byline: novel.userName || "",
                    siteName: "pixiv",
                    lang: "ja",
                    excerpt: "",
                    length: novel.characterCount || novel.content.length,
                    vertical: settings.viewMode === 1,
                    content: html
                });
            });
        })
        .catch(function () {
            // 専用の抜き出しに失敗したら、汎用の抜き出しに任せる
            completion(extractGeneric());
        });
    }
    
    // ==== MSN の記事専用の抜き出し ====
    //
    // MSN の記事ページは、本文を Web Components (cp-article など) の影の DOM の中に描くので、
    // document からは本文が一字も見えない (Readability も「読めそうか」の判定も空振りする)。
    // ページ自身が本文を取りに行く先 assets.msn.com/content/view/v2/Detail/{言語}/{記事 ID} に同じく問い合わせる。
    // JSON の body に本文の HTML が丸ごと入っているので、「続きを読む」の向こうも最初から全部読める。
    // 画像は <img data-document-id="cms/api/amp/image/{画像 ID}"> と札だけなので、imageResources から本物の URL を引く。

    // MSN の記事ページなら { locale, id } を、違うなら null を返す
    // (URL は /ja-jp/{分類}/{…}/{見出し}/ar-AA2hY2kl のような形。ar- が記事。ss- (写真集) や vi- (動画) は扱わない)
    function msnArticle() {
        if (!/(^|\.)msn\.com$/.test(location.hostname)) { return null; }
        var m = location.pathname.match(/^\/([a-z]{2}-[a-z]{2})\/.*\/ar-([A-Za-z0-9]+)\/?$/i);
        return m ? { locale: m[1].toLowerCase(), id: m[2] } : null;
    }

    function extractMSN(article, completion) {
        fetch("https://assets.msn.com/content/view/v2/Detail/" + article.locale + "/" + article.id)
        .then(function (response) {
            if (!response.ok) { throw new Error("HTTP " + response.status); }
            return response.json();
        })
        .then(function (json) {
            if (!json || !json.body) { throw new Error("本文データがありません"); }
            var doc = document.implementation.createHTMLDocument("");
            var root = doc.createElement("div");
            root.innerHTML = json.body;

            // 画像の札を、本物の画像と説明に差し替える
            var images = {};
            (json.imageResources || []).forEach(function (image) {
                // cmsId は「cms/api/amp/image/AA2hXpUA」のような道筋。最後の一節が画像 ID
                var id = (/([A-Za-z0-9]+)$/.exec(image.cmsId || "") || /entityid\/([A-Za-z0-9]+)/.exec(image.url || "") || [])[1];
                if (id) { images[id] = image; }
            });
            [].slice.call(root.querySelectorAll("img[data-document-id]")).forEach(function (img) {
                var id = (/([A-Za-z0-9]+)$/.exec(img.getAttribute("data-document-id")) || [])[1];
                var image = images[id];
                if (!image || !image.url) { img.parentNode.removeChild(img); return; }
                var figure = doc.createElement("figure");
                var picture = doc.createElement("img");
                picture.setAttribute("src", image.url);
                picture.setAttribute("alt", image.title || "");
                figure.appendChild(picture);
                var note = [image.caption, image.attribution].filter(function (t) { return t; }).join(" ");
                if (note) {
                    var caption = doc.createElement("figcaption");
                    caption.textContent = note;
                    figure.appendChild(caption);
                }
                // <p> の中に <figure> は置けないので、段落の中にあったら段落の前に出す
                var host = img.closest("p");
                if (host && host.parentNode) {
                    host.parentNode.insertBefore(figure, host);
                    img.parentNode.removeChild(img);
                } else {
                    img.parentNode.replaceChild(figure, img);
                }
            });

            var authors = (json.authors || []).map(function (a) { return a.name; }).filter(function (n) { return n; });
            var text = (root.textContent || "").replace(/\s+/g, "");
            completion({
                url: document.URL,
                title: json.title || document.title,
                byline: authors.join("、"),
                siteName: (json.provider && json.provider.name) || "MSN",
                lang: (json.locale || article.locale).split("-")[0],
                excerpt: json.abstract || "",
                length: text.length,
                content: trimTrailingLinks(root.innerHTML)
            });
        })
        .catch(function () {
            // 専用の抜き出しに失敗したら、汎用の抜き出しに任せる
            extractGenericJoined(completion);
        });
    }

    // ==== 入口 ====
    
    return {
        run: function (args) {
            var novelId = pixivNovelId();
            var msn = msnArticle();
            if (novelId) {
                extractPixivNovel(novelId, args.completionFunction);
            } else if (msn) {
                extractMSN(msn, args.completionFunction);
            } else {
                extractGenericJoined(args.completionFunction);
            }
        },
        // このページを読めそうか (アプリの「読む」ボタンを金に光らせるかどうか)。
        // 抜き出しはせずに、判定だけをする
        check: function () {
            return pixivNovelId() !== null || msnArticle() !== null || looksReadable(document);
        },

        // Mezzanine が閉じるときに Safari のページの中で呼ばれる
        finalize: function (args) {
            if (args && /^https?:\/\//.test(args.navigateTo)) {
                location.href = args.navigateTo;
            }
        }
    };
})();
